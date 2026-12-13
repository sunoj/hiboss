// Unit tests for Ed25519 license signing and Stripe webhook verification & fulfillment.
// Runs directly under Node 22+ (`node --test test/license.node-test.mjs`).

import assert from 'node:assert/strict';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { readFileSync } from 'node:fs';
import { signLicenseKey, verifyLicenseKey } from '../src/signing.ts';
import { processStripeEvent, verifyStripeSignature } from '../src/webhook.ts';

async function createEd25519Pair() {
  const pair = await crypto.subtle.generateKey({ name: 'Ed25519' }, true, ['sign', 'verify']);
  const pkcs8 = Buffer.from(await crypto.subtle.exportKey('pkcs8', pair.privateKey)).toString('base64');
  const rawPub = Buffer.from(await crypto.subtle.exportKey('raw', pair.publicKey)).toString('base64');
  return { pkcs8, rawPub };
}

async function signStripeWebhook(rawBody, secret, timestamp) {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const mac = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${timestamp}.${rawBody}`));
  const hex = Array.from(new Uint8Array(mac), (b) => b.toString(16).padStart(2, '0')).join('');
  return `t=${timestamp},v1=${hex}`;
}

function makeTestD1() {
  const db = new DatabaseSync(':memory:');
  db.exec(readFileSync(new URL('../migrations/0001_licenses.sql', import.meta.url), 'utf8'));
  return {
    get(id) {
      return db.prepare('SELECT * FROM licenses WHERE checkout_session_id = ?').get(id);
    },
    prepare(sql) {
      const statement = db.prepare(sql);
      return {
        bind(...args) {
          return {
            async first() { return statement.get(...args) ?? null; },
            async run() { return statement.run(...args); },
          };
        },
      };
    },
  };
}

function checkout(id, payment_status) {
  return { id, payment_status, metadata: { plan: 'pro_lifetime' }, amount_total: 199, currency: 'usd' };
}

test('Ed25519 sign and verify round-trip', async () => {
  const { pkcs8, rawPub } = await createEd25519Pair();
  const payload = { v: 1, id: 'lic_test_01', plan: 'pro_lifetime', issued_at: '2026-12-02T09:00:00Z' };
  const key = await signLicenseKey(payload, pkcs8);

  assert.ok(key.startsWith('HIBOSS-PRO-'));
  const verified = await verifyLicenseKey(key, rawPub);
  assert.deepEqual(verified, payload);

  const other = await createEd25519Pair();
  assert.equal(await verifyLicenseKey(key, other.rawPub), null);
});

test('Stripe webhook signature verification rejects stale or tampered payloads', async () => {
  const secret = 'whsec_test_secret_123';
  const body = JSON.stringify({ id: 'evt_1', type: 'checkout.session.completed' });
  const now = 1_796_173_800;
  const header = await signStripeWebhook(body, secret, now);

  assert.equal(await verifyStripeSignature(body, header, secret, now + 10), true);
  assert.equal(await verifyStripeSignature(body + ' ', header, secret, now + 10), false);
  assert.equal(await verifyStripeSignature(body, header, secret, now + 400), false);
});

test('Stripe fulfillment gates on payment_status and handles async payment events idempotently', async () => {
  const { pkcs8, rawPub } = await createEd25519Pair();
  const db = makeTestD1();

  // Delayed payment: completed with unpaid -> pending, no key yet.
  const unpaid = await processStripeEvent(
    {
      id: 'evt_1',
      type: 'checkout.session.completed',
      data: { object: checkout('cs_async_1', 'unpaid') },
    },
    db,
    pkcs8,
  );
  assert.equal(unpaid.action, 'pending');
  assert.equal(db.get('cs_async_1').license_key, null);

  // Async payment succeeds -> issues signed key.
  const paid = await processStripeEvent(
    {
      id: 'evt_2',
      type: 'checkout.session.async_payment_succeeded',
      data: { object: checkout('cs_async_1', 'paid') },
    },
    db,
    pkcs8,
  );
  assert.equal(paid.action, 'fulfilled');
  assert.ok(paid.license?.license_key);
  const verified = await verifyLicenseKey(paid.license.license_key, rawPub);
  assert.equal(verified?.plan, 'pro_lifetime');

  // Re-delivery is idempotent and returns the same key.
  const replay = await processStripeEvent(
    {
      id: 'evt_3',
      type: 'checkout.session.completed',
      data: { object: checkout('cs_async_1', 'paid') },
    },
    db,
    pkcs8,
  );
  assert.equal(replay.license?.license_key, paid.license.license_key);
});

test('failed async payments mark the checkout failed', async () => {
  const { pkcs8 } = await createEd25519Pair();
  const db = makeTestD1();
  const failed = await processStripeEvent(
    {
      id: 'evt_4',
      type: 'checkout.session.async_payment_failed',
      data: { object: checkout('cs_fail_1', 'unpaid') },
    },
    db,
    pkcs8,
  );
  assert.equal(failed.action, 'failed');
  assert.equal(db.get('cs_fail_1').status, 'failed');
});

test('unrelated purchases and missing payment status never issue Pro keys', async () => {
  const { pkcs8 } = await createEd25519Pair();
  const db = makeTestD1();
  for (const fields of [
    { payment_status: 'paid', metadata: { plan: 'another_product' } },
    { metadata: { plan: 'pro_lifetime' } },
  ]) {
    const event = {
      id: 'evt_other',
      type: 'checkout.session.completed',
      data: { object: { id: 'cs_other', ...fields } },
    };
    const result = await processStripeEvent(event, db, pkcs8);
    assert.equal(result.action, 'ignored');
    assert.equal(db.get('cs_other'), undefined);
  }
});

test('concurrent deliveries share one key and late failures cannot replace it', async () => {
  const { pkcs8, rawPub } = await createEd25519Pair();
  const db = makeTestD1();
  const session = checkout('cs_race', 'paid');
  const event = { id: 'evt_race', type: 'checkout.session.completed', data: { object: session } };
  const [a, b] = await Promise.all([
    processStripeEvent(event, db, pkcs8, '2026-12-02T09:00:00Z'),
    processStripeEvent(event, db, pkcs8, '2026-12-02T09:01:00Z'),
  ]);
  assert.ok(a.license.license_key === b.license.license_key);
  const payload = await verifyLicenseKey(a.license.license_key, rawPub);
  assert.equal(payload.id, db.get(session.id).license_id);
  const lateFailure = { ...event, type: 'checkout.session.async_payment_failed' };
  await processStripeEvent(lateFailure, db, pkcs8);
  assert.ok(db.get(session.id).license_key === a.license.license_key);
});

test('checkout page keeps activation and copy controls hidden while awaiting a key', async () => {
  const { renderSuccessPage } = await import('../src/pages.ts');
  const page = renderSuccessPage('cs_fixture');
  assert.match(page, /id="actions" hidden/);
  assert.doesNotMatch(page, /\.actions\s*\{[^}]*display:\s*flex/);
  assert.match(page, /actionsEl\.hidden = false/);
});
