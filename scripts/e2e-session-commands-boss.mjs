// The boss's side of e2e-session-commands.sh: a throwaway signing key and signed command requests.
// Usage: <seed | key-text | list SESSION | send SESSION NAME ARGS STATUS | answer MESSAGE>.
// Depends on Node Web Crypto; E2E_URL is the local Worker and E2E_KEY_FILE the key's path.

import { createHash, webcrypto } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';

const TOKEN = 'e2e-boss-token';
const { E2E_URL: url, E2E_KEY_FILE: file } = process.env;
const curve = { name: 'ECDSA', namedCurve: 'P-256' };
const encode = (value) => Buffer.from(value).toString('base64url');
const hash = (value, format) => createHash('sha256').update(value).digest(format);

async function loadKey() {
  if (!existsSync(file)) {
    const pair = await webcrypto.subtle.generateKey(curve, true, ['sign', 'verify']);
    writeFileSync(file, JSON.stringify({
      privateKey: await webcrypto.subtle.exportKey('jwk', pair.privateKey),
      publicKey: encode(await webcrypto.subtle.exportKey('raw', pair.publicKey)),
    }), { mode: 0o600 });
  }
  const { privateKey, publicKey } = JSON.parse(readFileSync(file, 'utf8'));
  return { privateKey, publicKey, id: hash(Buffer.from(publicKey, 'base64url'), 'base64url') };
}

async function request(method, path, body) {
  const response = await fetch(`${url}${path}`, {
    method, headers: { Authorization: `Bearer ${TOKEN}`, 'Content-Type': 'application/json' },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
  return { status: response.status, text: await response.text() };
}

async function sign(session, name, args) {
  const key = await loadKey();
  const header = { alg: 'ES256', kid: key.id, typ: 'hiboss-message+jws' };
  const payload = {
    version: 1, purpose: 'hiboss.boss-message', message_id: webcrypto.randomUUID(),
    issued_at: Math.floor(Date.now() / 1000), boss_id: 'e2e-boss',
    action: { kind: 'command', session_id: session, name, args }, body: args ? `/${name} ${args}` : `/${name}`,
  };
  const input = `${encode(JSON.stringify(header))}.${encode(JSON.stringify(payload))}`;
  const secret = await webcrypto.subtle.importKey('jwk', key.privateKey, curve, false, ['sign']);
  const signature = await webcrypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, secret, Buffer.from(input));
  return `${input}.${encode(signature)}`;
}

const commands = {
  async seed() {
    const key = await loadKey();
    return `INSERT INTO bosses (id, name, role) VALUES ('e2e-boss', 'E2E', 'admin');
      INSERT INTO boss_tokens (id, boss_id, label, token_hash) VALUES ('e2e-token', 'e2e-boss', 'e2e', '${hash(TOKEN, 'hex')}');
      INSERT INTO boss_signing_keys (id, boss_id, boss_token_id, algorithm, client_kind, public_key)
      VALUES ('${key.id}', 'e2e-boss', 'e2e-token', 'ES256', 'ios', '${key.publicKey}');`;
  },
  async 'key-text'() {
    const key = await loadKey();
    return `hiboss-boss-key:${encode(JSON.stringify({
      boss_id: 'e2e-boss', key_id: key.id, public_key: key.publicKey, client_kind: 'ios' }))}`;
  },
  async list(session) {
    const { text } = await request('GET', `/api/boss/sessions/${session}/commands`);
    return JSON.parse(text).commands.map(({ name }) => name).join(' ');
  },
  async send(session, name, args, expected) {
    const signed = await sign(session, name, args);
    const { status, text } = await request('POST', `/api/boss/sessions/${session}/commands`,
      { name, args, signed_message: signed });
    if (status !== Number(expected)) throw new Error(`${status}: ${text}`);
    return status === 201 ? JSON.parse(text).id : text;
  },
  async answer(message) {
    const { text } = await request('GET', '/api/boss/messages?limit=50');
    return JSON.parse(text).messages.find((row) => row.reply_to === message)?.body ?? '';
  },
};

const [command, ...args] = process.argv.slice(2);
console.log(await commands[command](...args));
