# Buyzo launch kit — Supabase + admin dashboard

This is a starter implementation, not a live deployment. It cannot connect to your real database until you create a Supabase project and configure its keys. Do not paste secret keys into chat or frontend code.

## Included
- `index.html`: minimal storefront connected to Supabase products (with clear demo/fallback messaging).
- `admin.html`: sign-in protected admin dashboard for products and orders.
- `supabase/schema.sql`: tables, indexes, Row Level Security (RLS), and safe starter policies.
- `supabase/functions/create-order/index.ts`: server-side order creation skeleton; validates product prices from database and creates a pending order. Extend address/stock validation before launch.
- `supabase/functions/razorpay-webhook/index.ts`: webhook verification skeleton for Razorpay; complete the verification and idempotency logic before production.
- `.env.example`: names of public frontend config values only.

## 1. Create the database
1. Create a Supabase project at https://supabase.com.
2. Open SQL Editor and run `supabase/schema.sql`.
3. In Authentication, enable an appropriate sign-in method (email/password is simplest).
4. Create your own user by signing up through the Supabase Auth flow or dashboard.
5. In SQL Editor, promote only your own verified user to admin:
   `update public.profiles set role = 'admin' where id = 'YOUR_AUTH_USER_UUID';`
   The profile row is created on signup. Never expose admin sign-up or allow users to set their own role.

## 2. Configure the storefront and admin
In `index.html` and `admin.html`, replace:
- `YOUR_SUPABASE_URL`
- `YOUR_SUPABASE_ANON_KEY`

These are the project URL and anon/public key from Supabase Project Settings → API. The anon key is designed for browser use only when RLS is enabled. Never put a `service_role` key in HTML, GitHub, or client-side JavaScript.

Run locally using a local static server, e.g. `python -m http.server 8080`, then visit `http://localhost:8080`. Opening files directly may cause module/network restrictions.

## 3. Admin use
Open `/admin.html`, sign in with the admin account, then manage products and view orders. RLS checks the role on the server; hiding a button is not security by itself.

## 4. Orders and payments
Do not take real payments until you have:
- a business/merchant account and gateway approval,
- a server-side order endpoint that validates prices, stock, delivery zone, discounts, and customer details,
- Razorpay order creation on the server using secret credentials stored as Supabase Edge Function secrets,
- payment signature verification on the server,
- a webhook with signature verification, event deduplication, and reliable status transitions,
- order confirmation only after verified payment, or an explicitly accepted COD order,
- refund/cancellation handling and reconciliation.

The provided Edge Function files are scaffolds and deliberately do not process real payments yet. Do not label an order paid based on a browser callback. Do not store card numbers, CVV, UPI PIN, or payment credentials.

## 5. Before public launch
- Replace sample products with accurate listings, real photos, stock and lawful pricing.
- Test RLS with an anonymous user, normal customer, and admin.
- Add address validation, delivery rules, tax/shipping calculations, inventory locking, rate limits, logs, backups, and monitoring.
- Publish contact details, privacy policy, terms, shipping, cancellation/returns/refund policies; check Indian legal/tax requirements for your business.
- Configure HTTPS, custom domain, backups, error monitoring and accessibility.
- Test failed payments, duplicate webhooks, out-of-stock races, refunds, and abandoned checkout.

This kit does not itself deploy a public URL or create a Supabase project. Those steps require your own account and explicit setup.
