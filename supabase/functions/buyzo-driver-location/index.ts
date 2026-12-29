import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return new Response(JSON.stringify({ error: "Method not allowed" }), { status: 405, headers: cors });

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    if (!url || !serviceKey || !anonKey) throw new Error("Tracking service is not configured.");

    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    if (!token) return new Response(JSON.stringify({ error: "Sign in is required." }), { status: 401, headers: cors });

    const userClient = createClient(url, anonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return new Response(JSON.stringify({ error: "Your session is invalid. Please sign in again." }), { status: 401, headers: cors });

    const body = await req.json();
    const orderId = body?.orderId;
    const latitude = body?.latitude;
    const longitude = body?.longitude;
    const accuracy = body?.accuracyM ?? null;
    if (typeof orderId !== "string" || !/^[0-9a-f-]{36}$/i.test(orderId) ||
        typeof latitude !== "number" || !Number.isFinite(latitude) || latitude < -90 || latitude > 90 ||
        typeof longitude !== "number" || !Number.isFinite(longitude) || longitude < -180 || longitude > 180 ||
        (accuracy !== null && (typeof accuracy !== "number" || !Number.isFinite(accuracy) || accuracy < 0))) {
      return new Response(JSON.stringify({ error: "Invalid order or GPS coordinates." }), { status: 400, headers: cors });
    }

    const admin = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: profile, error: profileError } = await admin.from("profiles").select("id,role").eq("id", authData.user.id).maybeSingle();
    if (profileError) throw profileError;
    if (!profile || profile.role !== "driver") return new Response(JSON.stringify({ error: "Only a registered driver account can share delivery GPS." }), { status: 403, headers: cors });

    const { data: order, error: orderError } = await admin.from("orders").select("id,assigned_driver_id,status").eq("id", orderId).maybeSingle();
    if (orderError) throw orderError;
    if (!order || order.assigned_driver_id !== authData.user.id || !["confirmed", "processing", "shipped"].includes(order.status)) {
      return new Response(JSON.stringify({ error: "This delivery is not assigned to your driver account or is not active." }), { status: 403, headers: cors });
    }

    const now = new Date().toISOString();
    const { error: writeError } = await admin.from("order_tracking_locations").upsert({
      order_id: orderId, driver_id: authData.user.id, latitude, longitude, accuracy_m: accuracy, updated_at: now,
    }, { onConflict: "order_id" });
    if (writeError) throw writeError;
    const { error: startError } = await admin.from("orders").update({ tracking_started_at: now, tracking_ended_at: null })
      .eq("id", orderId).eq("assigned_driver_id", authData.user.id);
    if (startError) throw startError;
    return new Response(JSON.stringify({ success: true, updatedAt: now }), { status: 200, headers: cors });
  } catch (error) {
    console.error("buyzo-driver-location error", error);
    return new Response(JSON.stringify({ error: "Could not save the GPS update. Please retry." }), { status: 500, headers: cors });
  }
});