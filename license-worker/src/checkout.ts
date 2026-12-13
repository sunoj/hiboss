// Stripe Checkout Session creation for HiBoss Pro ($1.99 launch offer, regular $3.99).
// Exports createProCheckoutSession using an instantiated Stripe client and dynamic payment methods.

import Stripe from 'stripe';
import type { Env } from './types';

export const STRIPE_API_VERSION = '2026-11-18.endive' as Stripe.LatestApiVersion;
export const CHECKOUT_INTEGRATION_ID = 'hiboss_pro_web_q4m8x2vn';
export const LAUNCH_PRICE_CENTS = 199;

export function makeStripeClient(apiKey: string): Stripe {
  return new Stripe(apiKey, {
    apiVersion: STRIPE_API_VERSION,
    httpClient: Stripe.createFetchHttpClient(),
  });
}

export async function createProCheckoutSession(env: Env): Promise<{ id: string; url: string }> {
  const stripe = makeStripeClient(env.STRIPE_API_KEY);
  const origin = env.PUBLIC_ORIGIN.replace(/\/+$/, '');
  const priceId = env.STRIPE_PRICE_ID?.trim();

  const lineItems: Stripe.Checkout.SessionCreateParams.LineItem[] = priceId
    ? [{ price: priceId, quantity: 1 }]
    : [
        {
          quantity: 1,
          price_data: {
            currency: 'usd',
            unit_amount: LAUNCH_PRICE_CENTS,
            product_data: {
              name: 'HiBoss Pro — Lifetime License',
              description: 'Launch offer ($1.99, regular $3.99). Lights up the Pro badge on macOS and iOS.',
            },
          },
        },
      ];

  // Omit payment_method_types so Stripe Dynamic Payment Methods stay enabled.
  const params: Stripe.Checkout.SessionCreateParams & { integration_identifier?: string } = {
    mode: 'payment',
    line_items: lineItems,
    allow_promotion_codes: true,
    success_url: `${origin}/success?session_id={CHECKOUT_SESSION_ID}`,
    cancel_url: `${origin}/cancelled`,
    metadata: { plan: 'pro_lifetime' },
    integration_identifier: CHECKOUT_INTEGRATION_ID,
  };

  const session = await stripe.checkout.sessions.create(params);
  if (!session.url) {
    throw new Error('Stripe did not return a checkout URL');
  }
  return { id: session.id, url: session.url };
}
