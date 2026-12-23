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
    if (!url || !serviceKey) throw new Error("Checkout server is not configured.");
    const db = createClient(url, serviceKey, { auth: { persistSession: false } });
    const body = await req.json();
    const customer = body?.customer ?? {};
    const items = body?.items;
    for (const key of ["name", "phone", "address", "city", "state", "postalCode"]) {
      if (typeof customer[key] !== "string" || !customer[key].trim()) return new Response(JSON.stringify({ error: "Please complete all required delivery fields." }), { status: 400, headers: cors });
    }
    if (!/^[0-9+() -]{8,20}$/.test(customer.phone.trim())) return new Response(JSON.stringify({ error: "Enter a valid phone number." }), { status: 400, headers: cors });
    if (!/^[0-9]{6}$/.test(customer.postalCode.trim())) return new Response(JSON.stringify({ error: "Enter a valid 6-digit PIN code." }), { status: 400, headers: cors });
    if (customer.name.trim().length > 120 || customer.address.trim().length > 500 || customer.city.trim().length > 100 || customer.state.trim().length > 100 || (customer.email && (typeof customer.email !== "string" || customer.email.length > 254))) return new Response(JSON.stringify({ error: "Some delivery details are too long." }), { status: 400, headers: cors });
    if (!Array.isArray(items) || items.length < 1 || items.length > 20) return new Response(JSON.stringify({ error: "Your cart is empty or contains too many different products." }), { status: 400, headers: cors });
    const quantities = new Map<string, number>();
    for (const item of items) {
      if (typeof item?.productId !== "string" || !Number.isInteger(item.quantity) || item.quantity < 1 || item.quantity > 99) return new Response(JSON.stringify({ error: "Invalid cart item." }), { status: 400, headers: cors });
      quantities.set(item.productId, (quantities.get(item.productId) ?? 0) + item.quantity);
    }
    const ids = [...quantities.keys()];
    const { data: products, error: productError } = await db.from("products").select("id,name,price_paise,stock_quantity,is_active").in("id", ids);
    if (productError) throw productError;
    if (!products || products.length !== ids.length) return new Response(JSON.stringify({ error: "A product in your cart is no longer available. Refresh the catalogue and try again." }), { status: 409, headers: cors });
    for (const p of products) {
      const qty = quantities.get(p.id)!;
      if (!p.is_active || p.stock_quantity < qty) return new Response(JSON.stringify({ error: p.stock_quantity < qty ? p.name + " does not have enough stock." : p.name + " is no longer available." }), { status: 409, headers: cors });
    }
    const orderItems = products.map(p => ({ product_id: p.id, product_name: p.name, unit_price_paise: p.price_paise, quantity: quantities.get(p.id)!, line_total_paise: p.price_paise * quantities.get(p.id)! }));
    const total = orderItems.reduce((sum, item) => sum + item.line_total_paise, 0);
    if (!Number.isSafeInteger(total) || total <= 0) return new Response(JSON.stringify({ error: "Unable to calculate this order total." }), { status: 400, headers: cors });
    const name = customer.name.trim(), phone = customer.phone.trim();
    const { data: order, error: orderError } = await db.from("orders").insert({
      user_id: null, customer_name: name,
      customer_email: typeof customer.email === "string" && customer.email.trim() ? customer.email.trim() : null,
      customer_phone: phone, shipping_name: name, shipping_phone: phone,
      shipping_address: customer.address.trim(), shipping_city: customer.city.trim(),
      shipping_state: customer.state.trim(), shipping_postal_code: customer.postalCode.trim(),
      shipping_landmark: typeof customer.landmark === "string" && customer.landmark.trim() ? customer.landmark.trim() : null,
      payment_method: "cod", payment_status: "unpaid", status: "confirmed", total_paise: total
    }).select("id,order_number,total_paise,status").single();
    if (orderError) throw orderError;
    const { error: itemsError } = await db.from("order_items").insert(orderItems.map(item => ({ ...item, order_id: order.id })));
    if (itemsError) { await db.from("orders").delete().eq("id", order.id); throw itemsError; }
    return new Response(JSON.stringify({ success: true, order: { orderNumber: order.order_number, totalPaise: order.total_paise, status: order.status } }), { status: 201, headers: cors });
  } catch (error) {
    console.error("Buyzo checkout error:", error);
    return new Response(JSON.stringify({ error: "We could not place your order right now. Please try again or contact Buyzo support." }), { status: 500, headers: cors });
  }
});
