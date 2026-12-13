# HiBoss Pro License Worker

Cloudflare Worker that handles Stripe Checkout (`$1.99` launch offer, regular `$3.99`, lifetime), verifies Stripe webhooks, and issues offline Ed25519-signed `HIBOSS-PRO-…` license keys for HiBoss Island (macOS) and connected iOS clients.

## Setup

1. **Create a Stripe Sandbox** for development and testing (recommended over the shared test mode sandbox), then create a **Restricted API Key** (`rk_…`) with write permission on Checkout Sessions.
2. **Generate an Ed25519 keypair:**
   ```bash
   cd license-worker
   npm install
   npm run keygen
   ```
   - Keep the generated private key file outside the repository. Existing keys are never overwritten.
   - Inject `HIBOSS_PRO_PUBLIC_KEY` into the macOS and iOS `Info.plist` (or `ProLicenseCatalog.embeddedPublicKeyBase64`).
3. **Create the D1 database and deploy:**
   ```bash
   cp wrangler.toml.example wrangler.toml
   npx wrangler d1 create hiboss-licenses   # paste database_id into wrangler.toml
   npx wrangler secret put STRIPE_API_KEY
   npx wrangler secret put STRIPE_WEBHOOK_SECRET
   npx wrangler secret put LICENSE_SIGNING_PRIVATE_KEY < ~/.hiboss-pro-signing.key
   npm run deploy
   ```
4. **Configure the Stripe Webhook endpoint:**
   Point `https://license.hiboss.org/v1/webhooks/stripe` to listen for:
   - `checkout.session.completed`
   - `checkout.session.async_payment_succeeded`
   - `checkout.session.async_payment_failed`

   Fulfillment is driven exclusively by verified webhook events (never the success page) for `pro_lifetime` sessions marked `paid` or `no_payment_required`.
