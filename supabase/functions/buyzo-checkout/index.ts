import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: cors });

const productKey = (p: any) => {
  const sku = typeof p.sku === "string" ? p.sku.trim().toLowerCase() : "";
  if (sku) return "sku:" + sku;
  return "name:" + String(p.name ?? "").trim().toLowerCase().replace(/\s+/g, " ") +
    "|category:" + String(p.category ?? "").trim().toLowerCase();
};

const distanceKm = (aLat: number, aLon: number, bLat: number, bLon: number) => {
  const rad = (n: number) => n * Math.PI / 180;
  const dLat = rad(bLat - aLat), dLon = rad(bLon - aLon);
  const h = Math.sin(dLat / 2) ** 2 +
    Math.cos(rad(aLat)) * Math.cos(rad(bLat)) * Math.sin(dLon / 2) ** 2;
  return 6371 * 2 * Math.asin(Math.min(1, Math.sqrt(h)));
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !serviceKey) throw new Error("Checkout server is not configured.");
    const db = createClient(url, serviceKey, { auth: { persistSession: false } });
    const body = await req.json();
    const customer = body?.customer ?? {};
    const location = body?.customerLocation;
    for (const key of ["name", "phone", "address", "city", "state", "postalCode"]) {
      if (typeof customer[key] !== "string" || !customer[key].trim()) {
        return json({ error: "Please complete all required delivery fields." }, 400);
      }
    }
    if (!/^[0-9+() -]{8,20}$/.test(customer.phone.trim())) return json({ error: "Enter a valid phone number." }, 400);
    if (!/^[0-9]{6}$/.test(customer.postalCode.trim())) return json({ error: "Enter a valid 6-digit PIN code." }, 400);
    if (customer.state.trim().toLowerCase() !== "uttar pradesh") return json({ error: "Buyzo currently delivers only in Uttar Pradesh." }, 400);
    if (customer.postalCode.trim() !== "221402") return json({ error: "Buyzo delivery is available only for PIN code 221402 currently." }, 403);
    if (customer.name.trim().length > 120 || customer.address.trim().length > 500 ||
        customer.city.trim().length > 100 || customer.state.trim().length > 100 ||
        (customer.email && (typeof customer.email !== "string" || customer.email.length > 254))) {
      return json({ error: "Some delivery details are too long." }, 400);
    }
    if (!Array.isArray(body?.items) || body.items.length < 1 || body.items.length > 20) {
      return json({ error: "Your cart is empty or contains too many different products." }, 400);
    }
    if (!location || !Number.isFinite(location.latitude) || !Number.isFinite(location.longitude) ||
        location.latitude < -90 || location.latitude > 90 || location.longitude < -180 || location.longitude > 180) {
      return json({ error: "To find the nearest shop, tap “Use my current location” and allow location access. Your cart has not been ordered." }, 400);
    }

    const quantities = new Map<string, number>();
    for (const item of body.items) {
      if (typeof item?.productId !== "string" || !Number.isInteger(item.quantity) || item.quantity < 1 || item.quantity > 99) {
        return json({ error: "Invalid cart item." }, 400);
      }
      quantities.set(item.productId, (quantities.get(item.productId) ?? 0) + item.quantity);
    }
    const ids = [...quantities.keys()];
    const { data: cartProducts, error: cartError } = await db.from("products")
      .select("id,name,category,sku,price_paise,is_active,moderation_status")
      .in("id", ids);
    if (cartError) throw cartError;
    if (!cartProducts || cartProducts.length !== ids.length) {
      return json({ error: "A product in your cart is no longer available. Refresh the catalogue and try again." }, 409);
    }
    for (const p of cartProducts) {
      if (!p.is_active || p.moderation_status !== "approved") {
        return json({ error: p.name + " is no longer available for ordering. Please edit your cart." }, 409);
      }
    }

    const { data: shops, error: shopsError } = await db.from("shops")
      .select("id,shop_name,latitude,longitude,service_pin_codes")
      .eq("status", "approved")
      .contains("service_pin_codes", [customer.postalCode.trim()])
      .not("latitude", "is", null)
      .not("longitude", "is", null);
    if (shopsError) throw shopsError;
    if (!shops?.length) {
      return json({ error: "We can’t place this order yet because no approved shop with a configured location currently serves PIN code 221402. Please edit your cart later or contact Buyzo support. No order was created." }, 409);
    }

    const { data: shopProducts, error: inventoryError } = await db.from("products")
      .select("id,shop_id,name,category,sku,price_paise,stock_quantity,is_active,moderation_status")
      .in("shop_id", shops.map((s: any) => s.id))
      .eq("is_active", true)
      .eq("moderation_status", "approved");
    if (inventoryError) throw inventoryError;

    const requested = cartProducts.map((p: any) => ({
      product: p, key: productKey(p), quantity: quantities.get(p.id)!,
    }));
    const candidates = shops.map((shop: any) => {
      const available = requested.map((wanted: any) => {
        const match = (shopProducts ?? []).find((p: any) =>
          p.shop_id === shop.id && productKey(p) === wanted.key &&
          Number.isInteger(p.stock_quantity) && p.stock_quantity >= wanted.quantity
        );
        return match ? { wanted, product: match } : null;
      });
      if (available.some((x: any) => x === null)) return null;
      return {
        shop,
        distance: distanceKm(location.latitude, location.longitude, shop.latitude, shop.longitude),
        lines: available as { wanted: any; product: any }[],
      };
    }).filter(Boolean).sort((a: any, b: any) => a.distance - b.distance);

    const chosen: any = candidates[0];
    if (!chosen) {
      const missing = requested.filter((wanted: any) => !(shopProducts ?? []).some((p: any) =>
        shops.some((s: any) => s.id === p.shop_id) && p.is_active &&
        p.moderation_status === "approved" && productKey(p) === wanted.key &&
        Number.isInteger(p.stock_quantity) && p.stock_quantity >= wanted.quantity
      )).map((x: any) => x.product.name);
      const details = missing.length ? " Items needing a cart change: " + missing.join(", ") + "." : "";
      return json({ error: "No single approved shop currently has every item in your basket in the required quantities." + details + " Please remove or reduce the unavailable items and try again. No order was created." }, 409);
    }

    const orderItems = chosen.lines.map(({ wanted, product }: any) => ({
      product_id: product.id,
      shop_id: chosen.shop.id,
      seller_status: "new",
      product_name: product.name,
      unit_price_paise: product.price_paise,
      quantity: wanted.quantity,
      line_total_paise: product.price_paise * wanted.quantity,
    }));
    const total = orderItems.reduce((sum: number, item: any) => sum + item.line_total_paise, 0);
    if (!Number.isSafeInteger(total) || total <= 0) return json({ error: "Unable to calculate this order total." }, 400);

    const name = customer.name.trim(), phone = customer.phone.trim();
    const { data: order, error: orderError } = await db.from("orders").insert({
      user_id: null, customer_name: name,
      customer_email: typeof customer.email === "string" && customer.email.trim() ? customer.email.trim() : null,
      customer_phone: phone, shipping_name: name, shipping_phone: phone,
      shipping_address: customer.address.trim(), shipping_city: customer.city.trim(),
      shipping_state: customer.state.trim(), shipping_postal_code: customer.postalCode.trim(),
      shipping_landmark: null, assigned_shop_id: chosen.shop.id,
      payment_method: "cod", payment_status: "unpaid", status: "confirmed", total_paise: total,
    }).select("id,order_number,total_paise,status").single();
    if (orderError) throw orderError;

    const { error: itemsError } = await db.from("order_items").insert(
      orderItems.map((item: any) => ({ ...item, order_id: order.id }))
    );
    if (itemsError) {
      await db.from("orders").delete().eq("id", order.id);
      throw itemsError;
    }
    return json({
      success: true,
      order: { orderNumber: order.order_number, totalPaise: order.total_paise, status: order.status },
      assignment: { shopName: chosen.shop.shop_name, distanceKm: Math.round(chosen.distance * 100) / 100 },
    }, 201);
  } catch (error) {
    console.error("Buyzo checkout error:", error);
    return json({ error: "We could not place your order right now. Please try again or contact Buyzo support." }, 500);
  }
});
