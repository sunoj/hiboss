// End-to-end contract for paired-device signatures and agent-visible provenance.
// Covers pairing key binding, downgrade rejection, tampering, and replay idempotency.
// Depends on the worker API, D1 test fixtures, and Web Crypto P-256 support.

import { testRequest, testJson } from '../test-request';
import { env } from 'cloudflare:test';
import type { AnsweredBy } from '../answered-by';
import { beforeAll, describe, expect, it } from 'vitest';
import { authHeaders, getTestAgentId, seedBossToken, seedDatabase } from '../test-helpers';
import { DISMISS_BODIES } from '../ask-dismissal';

const ROOT_TOKEN = `hb_boss_signing_root_${"01".repeat(8)}`;
const PARENT_ID = 'signed-reply-parent';
const FORM_PARENT_ID = 'signed-form-parent';
const FORM = { catalogVersion: 2, input: { type: 'RankedChoice', props: {
  label: 'Order', value: { $bindState: '/form/answer' },
  options: [{ id: 'a', label: 'A' }, { id: 'b', label: 'B' }] } } };
const encoder = new TextEncoder();
let bossId: string;
let signedToken: string;
let signingKeyId: string;
let signingKey: CryptoKey;

beforeAll(async () => {
  await seedDatabase();
  bossId = await seedBossToken('Signing Boss', 'admin', ROOT_TOKEN, 'signing-boss');
  await env.DB.prepare(
    'INSERT OR IGNORE INTO boss_agent_access (boss_id, agent_id) VALUES (?, ?)',
  ).bind(bossId, getTestAgentId()).run();
  await env.DB.prepare(
    "INSERT OR REPLACE INTO messages (id, agent_id, direction, mode, channel, body, status, priority) VALUES (?, ?, 'agent_to_boss', 'async', 'api', ?, 'sent', 'normal')",
  ).bind(PARENT_ID, getTestAgentId(), 'Approve signed change?').run();
  await env.DB.prepare(
    "INSERT OR REPLACE INTO messages (id, agent_id, direction, mode, channel, body, status, priority, metadata) VALUES (?, ?, 'agent_to_boss', 'blocking', 'api', ?, 'sent', 'normal', ?)",
  ).bind(FORM_PARENT_ID, getTestAgentId(), 'Order these', JSON.stringify({ form: FORM })).run();

  const pair = await pairSigningClient();
  signedToken = pair.token;
  signingKeyId = pair.signingKeyId;
  signingKey = pair.privateKey;
});

describe('paired-device message signing', () => {
  it('attaches the signed pairing key and token to the same ios client', async () => {
    const row = await env.DB.prepare(`SELECT c.kind, c.boss_id, t.client_id AS token_client, k.client_id AS key_client
      FROM boss_signing_keys k JOIN boss_tokens t ON t.id = k.boss_token_id
      JOIN boss_clients c ON c.id = k.client_id WHERE k.id = ?`).bind(signingKeyId)
      .first<{ kind: string; boss_id: string; token_client: string; key_client: string }>();
    expect(row).toMatchObject({ kind: 'ios', boss_id: bossId });
    expect(row?.token_client).toBeTruthy();
    expect(row?.token_client).toBe(row?.key_client);
  });

  it('binds the pairing token to the supplied P-256 public key', async () => {
    const row = await env.DB.prepare(
      'SELECT id, boss_id, algorithm, client_kind FROM boss_signing_keys WHERE id = ?',
    ).bind(signingKeyId).first<Record<string, unknown>>();
    expect(row).toEqual({
      id: signingKeyId,
      boss_id: bossId,
      algorithm: 'ES256',
      client_kind: 'ios',
    });
  });

  it('delivers a signed reply with independently verifiable provenance', async () => {
    const signedMessage = await signReply('Approve', crypto.randomUUID());
    const message = await testJson(201,
      reply({ body: 'Approve', source: 'discord', signed_message: signedMessage,
        answered_by: { client_id: 'fake', kind: 'ios', label: 'Fake Phone' } })) as SignedReplyResponse;
    expect(message.body).toBe('Approve');
    const device = await env.DB.prepare(`SELECT c.id AS client_id, c.kind, c.label FROM boss_clients c
      JOIN boss_signing_keys k ON k.client_id = c.id WHERE k.id = ?`)
      .bind(signingKeyId).first<AnsweredBy>();
    expect(message.metadata.answered_by).toEqual(device);
    expect(message.metadata.source).toBe('ios');
    expect(message.metadata.provenance.source).toBe('ios');
    expect(message.metadata.provenance.signature).toMatchObject({
      scheme: 'JWS-ES256',
      key_id: signingKeyId,
      signed_message: signedMessage,
    });

    const fetched = await testRequest('GET', `http://localhost/api/messages/${message.id}`, authHeaders());
    expect(fetched.status).toBe(200);
    expect((await fetched.json() as SignedReplyResponse).metadata.provenance)
      .toEqual(message.metadata.provenance);
  });

  it('signs a form answer and refuses one that differs from the signed value', async () => {
    const forged = await signReply('Order: A, B', crypto.randomUUID(), FORM_PARENT_ID, ['a', 'b']);
    const swapped = await reply({ body: 'Order: A, B', signed_message: forged, answers: ['b', 'a'] }, FORM_PARENT_ID);
    expect(swapped.status).toBe(401);
    const unsignedAnswers = await signReply('Order: A, B', crypto.randomUUID(), FORM_PARENT_ID);
    expect((await reply({ body: 'Order: A, B', signed_message: unsignedAnswers, answers: ['a', 'b'] }, FORM_PARENT_ID)).status).toBe(401);
    const signed = await signReply('Order: A, B', crypto.randomUUID(), FORM_PARENT_ID, ['a', 'b']);
    const stored = await testJson(201, reply({ body: 'Order: A, B', signed_message: signed, answers: ['a', 'b'] }, FORM_PARENT_ID)) as {
      metadata: { answers: unknown; provenance: { signature: { signed_message: string } } };
    };
    expect(stored.metadata.answers).toEqual(['a', 'b']);
    expect(stored.metadata.provenance.signature.signed_message).toBe(signed);
  });

  it('rejects unsigned messages from a token that has a signing key', async () => {
    const response = await reply({ body: 'Unsigned downgrade' });
    expect(response.status).toBe(401);
    expect(await response.text()).toBe('signed message required');
  });

  it('rejects an outer body that does not match the signed payload', async () => {
    const signedMessage = await signReply('Approve exactly this', crypto.randomUUID());
    const response = await reply({ body: 'Tampered body', signed_message: signedMessage });
    expect(response.status).toBe(401);
    expect(await response.text()).toBe('signed message does not match request');
  });

  it('returns the original reply when the signed message is replayed', async () => {
    const signedMessage = await signReply('Idempotent approval', crypto.randomUUID());
    const firstMessage = await testJson(201,
      reply({ body: 'Idempotent approval', signed_message: signedMessage })) as { id: string };
    const replay = await reply({ body: 'Idempotent approval', signed_message: signedMessage });
    expect(replay.status).toBe(200);
    expect((await replay.json() as { id: string }).id).toBe(firstMessage.id);
  });

  it('returns the accepted signed answer after its blocking decision closes', async () => {
    const parentId = crypto.randomUUID().replaceAll("-", ""); // production-shaped id; D1 caps LIKE patterns
    await env.DB.prepare(
      `INSERT INTO messages (id, agent_id, direction, mode, channel, body, status)
       VALUES (?, ?, 'agent_to_boss', 'blocking', 'api', 'Approve?', 'sent')`,
    ).bind(parentId, getTestAgentId()).run();
    const signedMessage = await signReply('Yes', crypto.randomUUID(), parentId);
    const payload = { body: 'Yes', signed_message: signedMessage };
    const accepted = await testJson(201, reply(payload, parentId)) as { id: string; body: string };
    await env.DB.prepare("UPDATE messages SET expires_at = '2020-01-01T00:00:00Z', metadata = ? WHERE id = ?")
      .bind(JSON.stringify({ options_expired: true }), parentId).run();

    const retry = await reply(payload, parentId);
    expect(retry.status).toBe(200);
    expect(await retry.json()).toEqual(accepted);
    const replies = await env.DB.prepare('SELECT id FROM messages WHERE reply_to = ?')
      .bind(parentId).all<{ id: string }>();
    expect(replies.results).toEqual([{ id: accepted.id }]);
    const newAnswer = await signReply('Another answer', crypto.randomUUID(), parentId);
    const rejected = await reply({ body: 'Another answer', signed_message: newAnswer }, parentId);
    expect(rejected.status).toBe(409);
    expect(await rejected.text()).toBe('decision no longer open');
  });
});

describe('signed dismissals', () => {
  const body = DISMISS_BODIES.none_fit;

  it('stores a dismissal only when its reason is signed', async () => {
    const parentId = await insertOptionAsk();
    const unsignedReason = await signReply(body, crypto.randomUUID(), parentId);
    expect((await dismissSigned(parentId, 'none_fit', unsignedReason)).status).toBe(401);
    const otherReason = await signReply(body, crypto.randomUUID(), parentId, undefined, 'skip');
    expect((await dismissSigned(parentId, 'none_fit', otherReason)).status).toBe(401);
    const signed = await signReply(body, crypto.randomUUID(), parentId, undefined, 'none_fit');
    const stored = await testJson(201, dismissSigned(parentId, 'none_fit', signed)) as SignedReplyResponse & {
      metadata: { dismissed: string };
    };
    expect(stored.body).toBe(body);
    expect(stored.metadata.dismissed).toBe('none_fit');
    expect(stored.metadata.provenance.signature.signed_message).toBe(signed);
  });

  it('refuses a signed dismissal sent as an ordinary reply', async () => {
    const parentId = await insertOptionAsk();
    const signed = await signReply(body, crypto.randomUUID(), parentId, undefined, 'none_fit');
    expect((await reply({ body, signed_message: signed }, parentId)).status).toBe(401);
  });
});

async function insertOptionAsk(): Promise<string> {
  const id = crypto.randomUUID().replaceAll('-', '');
  await env.DB.prepare(
    "INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority, metadata) VALUES (?, ?, 'agent_to_boss', 'async', 'api', 'Pick one', 'sent', 'normal', ?)",
  ).bind(id, getTestAgentId(), JSON.stringify({ options: ['A', 'B'] })).run();
  return id;
}

function dismissSigned(parentId: string, reason: string, signedMessage: string): Promise<Response> {
  return testRequest('POST', `http://localhost/api/boss/messages/${parentId}/dismiss`,
    bossHeaders(signedToken), { reason, signed_message: signedMessage });
}

async function pairSigningClient(): Promise<{
  token: string;
  signingKeyId: string;
  privateKey: CryptoKey;
}> {
  const issued = await testRequest('POST', 'http://localhost/api/boss/pairing', bossHeaders(ROOT_TOKEN));
  const { code } = await issued.json() as { code: string };
  const keys = await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign', 'verify'],
  );
  const publicKey = base64Url(new Uint8Array(await crypto.subtle.exportKey('raw', keys.publicKey)));
  const proof = base64Url(new Uint8Array(await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    keys.privateKey,
    pairingProof(code, 'ios', publicKey).buffer as ArrayBuffer,
  )));
  const grant = await testJson(200, testRequest('POST', 'http://localhost/api/pairing/redeem',
    { 'Content-Type': 'application/json' }, {
      code,
      device_label: 'Signed iPhone',
      signing: { algorithm: 'ES256', client_kind: 'ios', public_key: publicKey, proof },
    })) as { token: string; signing_key_id: string };
  return { token: grant.token, signingKeyId: grant.signing_key_id, privateKey: keys.privateKey };
}

async function signReply(
  body: string, messageId: string, parentId = PARENT_ID, answers?: unknown, dismiss?: string,
): Promise<string> {
  const header = base64Url(encoder.encode(JSON.stringify({
    alg: 'ES256', kid: signingKeyId, typ: 'hiboss-message+jws',
  })));
  const payload = base64Url(encoder.encode(JSON.stringify({
    version: 1,
    purpose: 'hiboss.boss-message',
    message_id: messageId,
    issued_at: Math.floor(Date.now() / 1000),
    boss_id: bossId,
    action: { kind: 'reply', message_id: parentId },
    body,
    ...(answers === undefined ? {} : { answers }),
    ...(dismiss === undefined ? {} : { dismiss }),
  })));
  const input = `${header}.${payload}`;
  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' }, signingKey, encoder.encode(input),
  );
  return `${input}.${base64Url(new Uint8Array(signature))}`;
}

function reply(payload: Record<string, unknown>, parentId = PARENT_ID): Promise<Response> {
  return testRequest('POST', `http://localhost/api/boss/messages/${parentId}/reply`,
    bossHeaders(signedToken), payload);
}

function bossHeaders(token: string): Record<string, string> {
  return { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
}

function pairingProof(code: string, clientKind: string, publicKey: string): Uint8Array {
  return encoder.encode(`hiboss-pair-v1\n${code}\n${clientKind}\n${publicKey}`);
}

function base64Url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
}

interface SignedReplyResponse {
  id: string;
  body: string;
  metadata: {
    answered_by?: AnsweredBy;
    source: string;
    provenance: {
      source: string;
      signature: Record<string, unknown>;
    };
  };
}
