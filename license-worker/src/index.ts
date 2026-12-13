// HiBoss Pro license Worker entrypoint: Stripe Checkout, signed webhooks, and key delivery.
// Exports default Cloudflare Worker fetch handler.

import { Hono } from 'hono';
import { createProCheckoutSession } from './checkout';
import { CSP_HEADER, renderCancelledPage, renderSuccessPage } from './pages';
import type { Env, StoredLicense } from './types';
import { processStripeEvent, verifyStripeSignature, type StripeEventEnvelope } from './webhook';

const app = new Hono<{ Bindings: Env }>();

app.use('*', async (c, next) => {
  c.header('Cache-Control', 'no-store');
  c.header('Referrer-Policy', 'no-referrer');
  await next();
});

app.get('/checkout', async (c) => {
  const session = await createProCheckoutSession(c.env);
  return c.redirect(session.url, 303);
});

app.post('/v1/checkout-sessions', async (c) => {
  const session = await createProCheckoutSession(c.env);
  return c.json(session, 201);
});

app.post('/v1/webhooks/stripe', async (c) => {
  const rawBody = await c.req.text();
  const signature = c.req.header('stripe-signature') ?? null;
  const valid = await verifyStripeSignature(rawBody, signature, c.env.STRIPE_WEBHOOK_SECRET);
  if (!valid) {
    return c.json({ error: 'invalid_signature' }, 400);
  }
  let event: StripeEventEnvelope;
  try {
    event = JSON.parse(rawBody) as StripeEventEnvelope;
  } catch {
    return c.json({ error: 'invalid_json' }, 400);
  }
  const result = await processStripeEvent(event, c.env.DB, c.env.LICENSE_SIGNING_PRIVATE_KEY);
  return c.json({ received: true, action: result.action });
});

app.get('/v1/licenses/by-session/:sessionId', async (c) => {
  const sessionId = c.req.param('sessionId').trim();
  if (!sessionId || sessionId.length > 128) {
    return c.json({ error: 'invalid_session_id' }, 400);
  }
  const row = await c.env.DB.prepare(
    'SELECT checkout_session_id, license_id, license_key, status FROM licenses WHERE checkout_session_id = ?',
  )
    .bind(sessionId)
    .first<Pick<StoredLicense, 'checkout_session_id' | 'license_id' | 'license_key' | 'status'>>();

  if (!row) return c.json({ status: 'pending' });
  if (row.status === 'fulfilled' && row.license_key) {
    return c.json({
      status: 'fulfilled',
      license_id: row.license_id,
      license_key: row.license_key,
    });
  }
  return c.json({ status: row.status });
});

app.get('/success', (c) => {
  const sessionId = c.req.query('session_id')?.trim() ?? '';
  if (!sessionId) return c.text('Missing session_id', 400);
  c.header('Content-Security-Policy', CSP_HEADER);
  return c.html(renderSuccessPage(sessionId));
});

app.get('/cancelled', (c) => {
  c.header('Content-Security-Policy', CSP_HEADER);
  return c.html(renderCancelledPage());
});

app.notFound((c) => c.json({ error: 'not_found' }, 404));
app.onError((_err, c) => c.json({ error: 'internal' }, 500));

export default app;
