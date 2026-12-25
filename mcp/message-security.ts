// Verifies message provenance before boss content enters MCP model context.
// Exports verifiable message types, recursive ES256 checks, assurance labels and shared JWS helpers.
// Depends on Web Crypto and strict JSON/base64url parsing only.

import { trustedKey } from './boss-pins.js';
import { verifyAgentRow } from './agent-provenance.js';

export const SIGNATURE_SCHEME = 'JWS-ES256';
const JWS_TYPE = 'hiboss-message+jws';
const MESSAGE_PURPOSE = 'hiboss.boss-message';

export interface VerifiableMessage {
  readonly id: string;
  readonly body: string;
  readonly direction: string;
  readonly reply_to?: string | null;
  readonly agent_id?: string | null;
  readonly session_id?: string | null;
  readonly target_agent_id?: string | null;
  readonly target_session_id?: string | null;
  readonly created_at?: string | null;
  readonly metadata?: Record<string, unknown> | null;
  readonly replies?: VerifiableMessage[];
}

export type MessageAssurance =
  | { readonly kind: 'verified'; readonly source: string; readonly keyId: string }
  | { readonly kind: 'attributed'; readonly source: string; readonly status: string }
  | { readonly kind: 'not_applicable' };

export interface ParsedJws {
  readonly header: Record<string, unknown>;
  readonly payload: Record<string, unknown>;
  readonly input: Uint8Array;
  readonly signature: Uint8Array;
}

export async function verifyMessage(message: VerifiableMessage): Promise<MessageAssurance> {
  const assurance = await verifySingle(message);
  for (const reply of message.replies ?? []) await verifyMessage(reply);
  return assurance;
}

export async function verifyMessages(messages: VerifiableMessage[]): Promise<void> {
  for (const message of messages) await verifyMessage(message);
}

export function assuranceLabel(assurance: MessageAssurance): string {
  if (assurance.kind === 'verified') return `${assurance.source}/verified`;
  if (assurance.kind === 'attributed') return `${assurance.source}/${assurance.status}`;
  return 'agent';
}

async function verifySingle(message: VerifiableMessage): Promise<MessageAssurance> {
  if (message.direction !== 'boss_to_agent') return verifyAgentRow(message);
  const metadata = message.metadata;
  if (!metadata) throw failure(message, 'missing metadata');
  const provenance = asRecord(metadata.provenance);
  if (!provenance) throw failure(message, 'missing provenance');
  if (provenance.version !== 1) throw failure(message, 'unsupported provenance version');
  const source = requiredString(message, provenance, 'source');
  if (metadata.source !== source) throw failure(message, 'source attribution mismatch');
  const signature = asRecord(provenance.signature);
  if (!signature) throw failure(message, 'missing signature state');
  return signature.scheme === undefined
    ? verifyAttribution(message, signature, source)
    : verifySignature(message, provenance, signature, source);
}

export function verifyAttribution(
  message: VerifiableMessage,
  signature: Record<string, unknown>,
  source: string,
): MessageAssurance {
  const status = requiredString(message, signature, 'status');
  const expected = source === 'discord' || source === 'telegram'
    ? 'unsupported'
    : source === 'api' || source === 'agent'
      ? 'not_configured'
      : source === 'system' ? 'not_applicable' : null;
  if (!expected) throw failure(message, 'unsigned native source');
  if (status !== expected) throw failure(message, 'invalid signature status for source');
  return { kind: 'attributed', source, status };
}

async function verifySignature(
  message: VerifiableMessage,
  provenance: Record<string, unknown>,
  signature: Record<string, unknown>,
  source: string,
): Promise<MessageAssurance> {
  if (source !== 'ios' && source !== 'macos') throw failure(message, 'signed source is not native');
  if (signature.scheme !== SIGNATURE_SCHEME) throw failure(message, 'unsupported signature scheme');
  const keyId = requiredString(message, signature, 'key_id');
  const bossId = String(asRecord(provenance.actor)?.id ?? '');
  let offered = requiredString(message, signature, 'public_key');
  try { offered = trustedKey(bossId, keyId, offered); } catch (error) { throw failure(message, (error as Error).message); }
  const publicKey = decode(message, offered);
  const derivedKeyId = new Uint8Array(await crypto.subtle.digest('SHA-256', arrayBuffer(publicKey)));
  if (!equalBytes(decode(message, keyId), derivedKeyId)) {
    throw failure(message, 'signing key identifier mismatch');
  }
  const compact = requiredString(message, signature, 'signed_message');
  const parsed = parseJws(message, compact);
  validateHeader(message, parsed.header, keyId);
  const key = await importPublicKey(message, publicKey);
  const valid = await crypto.subtle.verify(
    { name: 'ECDSA', hash: 'SHA-256' }, key,
    arrayBuffer(parsed.signature), arrayBuffer(parsed.input),
  );
  if (!valid) throw failure(message, 'invalid ES256 signature');
  validatePayload(message, provenance, parsed.payload);
  return { kind: 'verified', source, keyId };
}

export function parseJws(message: VerifiableMessage, compact: string): ParsedJws {
  const segments = compact.split('.');
  if (segments.length !== 3 || segments.some((segment) => !segment)) {
    throw failure(message, 'malformed compact JWS');
  }
  const [encodedHeader, encodedPayload, encodedSignature] = segments as [string, string, string];
  const signature = decode(message, encodedSignature);
  if (signature.length !== 64) throw failure(message, 'invalid ES256 signature length');
  return {
    header: decodeJson(message, encodedHeader, 'header'),
    payload: decodeJson(message, encodedPayload, 'payload'),
    input: new TextEncoder().encode(`${encodedHeader}.${encodedPayload}`),
    signature,
  };
}

function validateHeader(
  message: VerifiableMessage,
  header: Record<string, unknown>,
  keyId: string,
): void {
  if (header.alg !== 'ES256' || header.typ !== JWS_TYPE || header.kid !== keyId) {
    throw failure(message, 'JWS header mismatch');
  }
}

function validatePayload(
  message: VerifiableMessage,
  provenance: Record<string, unknown>,
  payload: Record<string, unknown>,
): void {
  const action = asRecord(payload.action);
  if (payload.version !== 1 || payload.purpose !== MESSAGE_PURPOSE || !action) {
    throw failure(message, 'signed payload contract mismatch');
  }
  if (typeof payload.message_id !== 'string' || !payload.message_id
    || typeof payload.issued_at !== 'number' || !Number.isInteger(payload.issued_at)) {
    throw failure(message, 'invalid signed message identity');
  }
  if (payload.body !== message.body) throw failure(message, 'signed body mismatch');
  if (action.kind === 'reply') {
    if (action.message_id !== message.reply_to) throw failure(message, 'signed reply target mismatch');
  } else if (action.kind === 'command') {
    validateCommand(message, action);
  } else {
    throw failure(message, 'signed payload contract mismatch');
  }
  const actor = asRecord(provenance.actor);
  if (payload.boss_id !== actor?.id) throw failure(message, 'signed boss identity mismatch');
  if (canonicalJson(message.metadata?.answers) !== canonicalJson(payload.answers)) {
    throw failure(message, 'signed answers mismatch');
  }
  if (message.metadata?.dismissed !== payload.dismiss) throw failure(message, 'signed dismissal mismatch');
}

/** A signed command's row must carry the same session, text and metadata, and answer nothing. */
function validateCommand(message: VerifiableMessage, action: Record<string, unknown>): void {
  const { session_id: session, name, args } = action;
  if (typeof session !== 'string' || typeof name !== 'string' || typeof args !== 'string') {
    throw failure(message, 'signed payload contract mismatch');
  }
  if (message.body !== (args ? `/${name} ${args}` : `/${name}`)) throw failure(message, 'signed command text mismatch');
  if (message.reply_to) throw failure(message, 'a signed command is not a reply');
  if (message.target_session_id !== session) throw failure(message, 'signed command session mismatch');
  const stored = asRecord(message.metadata?.command);
  if (stored?.name !== name || stored.args !== args) throw failure(message, 'signed command metadata mismatch');
}

/** Key-sorted JSON, as the server compares answers; undefined stays undefined. */
function canonicalJson(value: unknown): string | undefined {
  if (value === undefined) return undefined;
  if (Array.isArray(value)) return `[${value.map((item) => canonicalJson(item) ?? 'null').join(',')}]`;
  if (value !== null && typeof value === 'object') {
    const entries = Object.entries(value as Record<string, unknown>).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
    return `{${entries.map(([key, child]) => `${JSON.stringify(key)}:${canonicalJson(child) ?? 'null'}`).join(',')}}`;
  }
  return JSON.stringify(value);
}

export async function importPublicKey(message: VerifiableMessage, value: Uint8Array): Promise<CryptoKey> {
  if (value.length !== 65) throw failure(message, 'invalid P-256 public key length');
  try {
    return await crypto.subtle.importKey(
      'raw', arrayBuffer(value), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify'],
    );
  } catch {
    throw failure(message, 'invalid P-256 public key');
  }
}

function decodeJson(
  message: VerifiableMessage,
  encoded: string,
  part: string,
): Record<string, unknown> {
  try {
    const value: unknown = JSON.parse(new TextDecoder().decode(decode(message, encoded)));
    const record = asRecord(value);
    if (!record) throw new Error('not an object');
    return record;
  } catch {
    throw failure(message, `invalid JWS ${part}`);
  }
}

export function decodeRequired(
  message: VerifiableMessage,
  record: Record<string, unknown>,
  key: string,
): Uint8Array {
  return decode(message, requiredString(message, record, key));
}

export function decode(message: VerifiableMessage, value: string): Uint8Array {
  if (!/^[A-Za-z0-9_-]+$/.test(value) || value.length % 4 === 1) {
    throw failure(message, 'invalid base64url encoding');
  }
  const bytes = Uint8Array.from(Buffer.from(value, 'base64url'));
  if (Buffer.from(bytes).toString('base64url') !== value) {
    throw failure(message, 'non-canonical base64url encoding');
  }
  return bytes;
}

export function requiredString(
  message: VerifiableMessage,
  record: Record<string, unknown>,
  key: string,
): string {
  const value = record[key];
  if (typeof value !== 'string' || !value) throw failure(message, `missing ${key}`);
  return value;
}

export function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === 'object' && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

export function arrayBuffer(value: Uint8Array): ArrayBuffer {
  return value.slice().buffer as ArrayBuffer;
}

export function equalBytes(left: Uint8Array, right: Uint8Array): boolean {
  return left.length === right.length && left.every((byte, index) => byte === right[index]);
}

export function failure(message: VerifiableMessage, detail: string): Error {
  return new Error(`message ${message.id} failed provenance verification: ${detail}`);
}
