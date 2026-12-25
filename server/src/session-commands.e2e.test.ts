// Session commands end to end: registration, the boss's list, and signed invocation.
// Covers signature binding, retries, role and agent access, ended sessions and cross-kind signatures.
// Depends on the real Worker, D1 migrations, Web Crypto P-256 and the shared command fixture.

import { env } from 'cloudflare:test';
import { beforeAll, describe, expect, it } from 'vitest';
import fixtureText from '../../docs/fixtures/signed-session-command.json?raw';
import { hashApiKey } from './middleware/auth';
import { verifySignedPayload } from './message-security/boss-message';
import type { SignedBossPayload } from './message-security/types';
import { commandBody } from './session-commands';
import { authHeaders, createAgentAuth, getTestAgentId, seedBossToken, seedDatabase } from './test-helpers';
import { testJson, testRequest } from './test-request';

const SESSION = 'command-session';
const COMMANDS = [
  { name: 'return', description: 'Return the current result' },
  { name: 'ai', description: 'Ask the AI', input: { hint: '翻译 …', required: true } },
];
const headers = (token: string) => ({ Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' });
const encoder = new TextEncoder();
let bossId: string;
let keys: CryptoKeyPair;

type Stored = { id: string; body: string; target_session_id: string; reply_to: string | null;
  metadata: { command: unknown; source: string } };

beforeAll(async () => {
  await seedDatabase();
  await createAgentAuth('other-command-agent', 'other-command-key');
  bossId = await seedBossToken('Commander', 'manager', 'command-signed');
  await env.DB.prepare('INSERT INTO boss_tokens (boss_id, label, token_hash) VALUES (?, ?, ?)')
    .bind(bossId, 'bearer', await hashApiKey('command-bearer')).run();
  const viewer = await seedBossToken('Command viewer', 'viewer', 'command-viewer');
  for (const id of [bossId, viewer]) await env.DB.prepare(
    'INSERT OR IGNORE INTO boss_agent_access (boss_id, agent_id) VALUES (?, ?)').bind(id, getTestAgentId()).run();
  keys = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']) as CryptoKeyPair;
  const publicKey = base64Url(new Uint8Array(await crypto.subtle.exportKey('raw', keys.publicKey) as ArrayBuffer));
  const token = await env.DB.prepare('SELECT id FROM boss_tokens WHERE boss_id = ? ORDER BY rowid LIMIT 1')
    .bind(bossId).first<{ id: string }>();
  await env.DB.prepare(`INSERT INTO boss_signing_keys (id, boss_id, boss_token_id, algorithm, client_kind, public_key)
    VALUES ('command-key', ?, ?, 'ES256', 'ios', ?)`).bind(bossId, token!.id, publicKey).run();
});

describe('registering commands', () => {
  it('takes the list with the session and keeps it when a later registration omits it', async () => {
    await testJson(201, register({ commands: COMMANDS }));
    expect(await listed()).toEqual(COMMANDS);
    await testJson(201, register({}));
    expect(await listed()).toHaveLength(2);
    await testJson(201, register({ commands: [] }));
    expect(await listed()).toEqual([]);
  });

  it('replaces the whole list, and refuses a bad list without changing it', async () => {
    await testJson(200, put([COMMANDS[0]]));
    for (const [bad, field] of [
      [[{ name: 'Bad Name', description: 'x' }], 'commands[0].name'],
      [[COMMANDS[0], COMMANDS[0]], 'commands[1].name'],
      [[{ name: 'a', description: 'two\nlines' }], 'commands[0].description'],
      [[{ name: 'a', description: 'x'.repeat(101) }], 'commands[0].description'],
      [[{ name: 'a', description: 'x', input: { hint: '' } }], 'commands[0].input.hint'],
      [[{ name: 'a', description: 'x', input: { hint: 'h', required: 'yes' } }], 'commands[0].input.required'],
      [Array.from({ length: 21 }, (_, index) => ({ name: `c${index}`, description: 'x' })), 'at most 20'],
      [undefined, 'must be an array'],
    ] as const) {
      const refused = await put(bad);
      expect(refused.status).toBe(400);
      expect(await refused.text()).toContain(field);
    }
    expect((await register({ commands: [{ name: 'BAD' }] })).status).toBe(400);
    expect(await listed()).toEqual([COMMANDS[0]]);
  });

  it('belongs to the owning agent, and goes with the session', async () => {
    expect((await put(COMMANDS, headers('other-command-key'))).status).toBe(404);
    await testJson(201, register({ commands: COMMANDS }, 'command-gone'));
    expect((await testRequest('DELETE', 'http://localhost/api/sessions/command-gone', authHeaders())).status).toBe(200);
    expect(await env.DB.prepare("SELECT 1 FROM session_commands WHERE session_id = 'command-gone'").first()).toBeNull();
  });
});

describe('sending a command', () => {
  beforeAll(async () => { await testJson(200, put(COMMANDS)); });

  it('stores a signed command as a message for exactly this session, and the agent can answer it', async () => {
    const stored = await testJson(201, invoke('ai', '翻译 hello')) as Stored;
    expect(stored).toMatchObject({ body: '/ai 翻译 hello', target_session_id: SESSION, reply_to: null,
      metadata: { source: 'ios', command: { name: 'ai', args: '翻译 hello' } } });
    const event = await env.DB.prepare('SELECT session_id FROM session_events WHERE message_id = ?')
      .bind(stored.id).first<{ session_id: string }>();
    expect(event?.session_id).toBe(SESSION);
    const answer = await testRequest('POST', `http://localhost/api/messages/${stored.id}/reply`, authHeaders(), { body: '你好' });
    expect(answer.status).toBe(201);
  });

  it('returns the stored message for a retry, and refuses the same id for another command', async () => {
    const id = crypto.randomUUID();
    const first = await testJson(201, invoke('return', '', { id })) as Stored;
    expect(first.body).toBe('/return');
    expect((await testJson(200, invoke('return', '', { id })) as Stored).id).toBe(first.id);
    expect((await invoke('ai', 'x', { id })).status).toBe(409);
  });

  it('refuses a request that differs from what was signed', async () => {
    for (const signed of [
      { name: 'return' }, { args: 'other' }, { session: 'other-session' }, { boss: 'other-boss' }, { body: '/ai other' },
    ]) expect((await invoke('ai', 'text', signed)).status).toBe(401);
    expect((await invoke('ai', 'text', { issuedAt: Math.floor(Date.now() / 1000) - 3600 })).status).toBe(401);
    const unsigned = await testRequest('POST', url(), headers('command-signed'), { name: 'ai', args: 'text' });
    expect(unsigned.status).toBe(401);
  });

  it('never accepts a client without a signing key, or a viewer', async () => {
    const payload = { name: 'ai', args: 'text', signed_message: await sign('ai', 'text') };
    expect((await testRequest('POST', url(), headers('command-bearer'), payload)).status).toBe(403);
    const viewer = await testRequest('POST', url(), headers('command-viewer'), payload);
    expect([viewer.status, await viewer.text()]).toEqual([403, 'viewer cannot send commands']);
  });

  it('refuses a webhook integration, a revoked key, and a list for another agent\'s session', async () => {
    const kind = (value: string) => env.DB.prepare('UPDATE api_keys SET kind = ? WHERE id = ?').bind(value, getTestAgentId()).run();
    const before = await env.DB.prepare('SELECT kind FROM api_keys WHERE id = ?').bind(getTestAgentId()).first<{ kind: string }>();
    await kind('integration');
    expect((await invoke('return', '')).status).toBe(409);
    await kind(before!.kind);
    await env.DB.prepare("UPDATE boss_signing_keys SET revoked_at = datetime('now') WHERE id = 'command-key'").run();
    expect((await invoke('return', '')).status).toBe(403);
    await env.DB.prepare("UPDATE boss_signing_keys SET revoked_at = NULL WHERE id = 'command-key'").run();
    const stolen = await testRequest('POST', 'http://localhost/api/sessions', headers('other-command-key'), { id: SESSION, commands: [] });
    expect(stolen.status).toBe(409);
    expect(await listed()).toEqual(COMMANDS);
  });

  it('stores two concurrent sends of one signed id once', async () => {
    const id = crypto.randomUUID();
    const answers = await Promise.all([invoke('return', '', { id }), invoke('return', '', { id })]);
    const rows = await Promise.all(answers.map(async (answer) => (await answer.json() as Stored).id));
    expect(new Set(rows).size).toBe(1);
  });

  it('keeps command and reply signatures apart', async () => {
    await env.DB.prepare(`INSERT INTO messages (id, agent_id, direction, mode, channel, body, status, priority)
      VALUES ('command-parent', ?, 'agent_to_boss', 'async', 'api', 'Q', 'sent', 'normal')`).bind(getTestAgentId()).run();
    const asReply = await testRequest('POST', 'http://localhost/api/boss/messages/command-parent/reply',
      headers('command-signed'), { body: '/ai text', signed_message: await sign('ai', 'text') });
    expect(asReply.status).toBe(401);
    const reply = await jws({ action: { kind: 'reply', message_id: 'command-parent' }, body: '/ai text' });
    expect((await testRequest('POST', url(), headers('command-signed'),
      { name: 'ai', args: 'text', signed_message: reply })).status).toBe(401);
  });

  it('refuses commands the session does not offer, a missing argument, and untrimmed text', async () => {
    const unknown = await invoke('gone', '');
    expect([unknown.status, await unknown.text()]).toEqual([409, 'unknown_command']);
    expect((await invoke('ai', '')).status).toBe(400);
    expect((await invoke('ai', ' text ')).status).toBe(400);
    expect((await invoke('ai', 'x'.repeat(4001))).status).toBe(400);
  });

  it('offers and accepts nothing once the session completed', async () => {
    await testJson(201, register({ status: 'completed' }));
    expect(await listed()).toEqual([]);
    const ended = await invoke('return', '');
    expect([ended.status, await ended.text()]).toEqual([409, 'session_ended']);
    await testJson(201, register({}));
    expect(await listed()).toEqual(COMMANDS);
  });

  it('is limited to sessions of agents the boss can reach, by exact id', async () => {
    await env.DB.prepare("INSERT INTO sessions (id, agent_id) VALUES ('foreign-session', 'other-command-agent')").run();
    expect((await invoke('return', '', {}, 'foreign-session')).status).toBe(404);
    expect((await invoke('return', '', {}, 'command-sess')).status).toBe(404);
    expect((await testRequest('GET', url('foreign-session'), headers('command-signed'))).status).toBe(404);
  });
});

it('reads the shared command payload and derives the same message text', async () => {
  const { payload, message } = JSON.parse(fixtureText) as { payload: SignedBossPayload; message: { body: string } };
  const publicKey = base64Url(new Uint8Array(await crypto.subtle.exportKey('raw', keys.publicKey) as ArrayBuffer));
  expect(await verifySignedPayload(await jws({ ...payload }), { id: 'command-key', boss_id: 'boss-1',
    boss_token_id: 'token-1', algorithm: 'ES256', client_kind: 'ios', public_key: publicKey })).toEqual(payload);
  if (payload.action.kind !== 'command') throw new Error('the fixture is not a command');
  expect(commandBody(payload.action.name, payload.action.args)).toBe(message.body);
});

function url(session = SESSION): string {
  return `http://localhost/api/boss/sessions/${session}/commands`;
}

function register(fields: Record<string, unknown>, id = SESSION): Promise<Response> {
  return testRequest('POST', 'http://localhost/api/sessions', authHeaders(),
    { id, project: 'commands', label: 'commands/main', ...fields });
}

function put(commands: unknown, auth = authHeaders()): Promise<Response> {
  return testRequest('PUT', `http://localhost/api/sessions/${SESSION}/commands`, auth, { commands });
}

async function listed(): Promise<unknown> {
  return (await testJson(200, testRequest('GET', url(), headers('command-signed'))) as { commands: unknown }).commands;
}

interface Signed { id?: string; name?: string; args?: string; session?: string; boss?: string; body?: string; issuedAt?: number }

async function invoke(name: string, args: string, signed: Signed = {}, session = SESSION): Promise<Response> {
  return testRequest('POST', url(session), headers('command-signed'),
    { name, args, signed_message: await sign(name, args, signed, session) });
}

function sign(name: string, args: string, signed: Signed = {}, session = SESSION): Promise<string> {
  return jws({
    message_id: signed.id ?? crypto.randomUUID(), boss_id: signed.boss ?? bossId,
    issued_at: signed.issuedAt ?? Math.floor(Date.now() / 1000),
    action: { kind: 'command', session_id: signed.session ?? session, name: signed.name ?? name, args: signed.args ?? args },
    body: signed.body ?? (args ? `/${name} ${args}` : `/${name}`),
  });
}

async function jws(fields: Record<string, unknown>): Promise<string> {
  const encode = (value: unknown) => base64Url(encoder.encode(JSON.stringify(value)));
  const input = `${encode({ alg: 'ES256', kid: 'command-key', typ: 'hiboss-message+jws' })}.${encode({
    version: 1, purpose: 'hiboss.boss-message', message_id: crypto.randomUUID(), boss_id: bossId,
    issued_at: Math.floor(Date.now() / 1000), ...fields })}`;
  const signature = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, keys.privateKey, encoder.encode(input));
  return `${input}.${base64Url(new Uint8Array(signature))}`;
}

function base64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}
