// Middleware that enforces API key authentication and related helpers.
// Exports agent auth, boss auth, dual auth, hashing, and context helpers.
// Depends on Hono context types and the shared Env definition.

import { Context, Next } from 'hono';
import type { Env } from '../types';
import type { ClientId } from '../boss-clients/types';
import type { AgentKeyId } from '../agent-keys/types';

type AuthContext = Context<{ Bindings: Env }> & {
  agentId?: string;
  agentKeyId?: AgentKeyId | null;
  bossId?: string;
  bossTokenId?: string;
  clientId?: ClientId | null;
  bossRole?: string;
  bossName?: string;
};

export async function hashApiKey(token: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}

/** Constant-time string comparison; avoids leaking secret length-prefix via timing. */
export function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const aBytes = enc.encode(a);
  const bBytes = enc.encode(b);
  if (aBytes.length !== bBytes.length) return false;
  let diff = 0;
  for (let i = 0; i < aBytes.length; i++) diff |= aBytes[i] ^ bBytes[i];
  return diff === 0;
}

export function getAgentId(c: Context<{ Bindings: Env }>): string {
  const ctx = c as AuthContext;
  if (!ctx.agentId) {
    throw new Error('agent context missing');
  }
  return ctx.agentId;
}

export function getBossId(c: Context<{ Bindings: Env }>): string {
  const ctx = c as AuthContext;
  if (!ctx.bossId) {
    throw new Error('boss context missing');
  }
  return ctx.bossId;
}

export function getBossTokenId(c: Context<{ Bindings: Env }>): string {
  const ctx = c as AuthContext;
  if (!ctx.bossTokenId) {
    throw new Error('boss token context missing');
  }
  return ctx.bossTokenId;
}

export function getClientId(c: Context<{ Bindings: Env }>): ClientId | null {
  return (c as AuthContext).clientId ?? null;
}

export function getAgentKeyId(c: Context<{ Bindings: Env }>): AgentKeyId | null {
  return (c as AuthContext).agentKeyId ?? null;
}

export function getBossRole(c: Context<{ Bindings: Env }>): string {
  return (c as AuthContext).bossRole ?? 'viewer';
}

export function getBossName(c: Context<{ Bindings: Env }>): string {
  return (c as AuthContext).bossName ?? 'boss';
}

/** Extract bearer token from Authorization header. */
function extractToken(c: Context<{ Bindings: Env }>): string | null {
  const header = c.req.header('authorization') ?? c.req.header('Authorization');
  if (!header?.toLowerCase().startsWith('bearer ')) return null;
  const token = header.slice(7).trim();
  return token || null;
}

/** Agent-only authentication through independently revocable credentials. */
export async function apiAuth(c: AuthContext, next: Next): Promise<Response | void> {
  const token = extractToken(c);
  if (!token) return c.text('Unauthorized', 401);
  const keyHash = await hashApiKey(token);
  if (!await resolveAgentAuth(c, keyHash)) return c.text('Unauthorized', 401);
  return next();
}

/** Boss-only authentication: requires a boss token. */
export async function bossAuth(c: AuthContext, next: Next): Promise<Response | void> {
  const token = extractToken(c);
  if (!token) return c.text('Unauthorized', 401);
  const keyHash = await hashApiKey(token);
  if (!await resolveBossAuth(c, keyHash)) return c.text('Unauthorized', 401);
  return next();
}

/** Dual auth: accepts either agent or boss token. Sets appropriate context. */
export async function dualAuth(c: AuthContext, next: Next): Promise<Response | void> {
  const token = extractToken(c);
  if (!token) return c.text('Unauthorized', 401);
  const keyHash = await hashApiKey(token);
  // Both lookups in one round trip; an agent credential still wins over a boss credential.
  const [agent, boss] = await Promise.all([findAgent(c.env.DB, keyHash), findBoss(c.env.DB, keyHash)]);
  if (agent) { applyAgent(c, agent); return next(); }
  if (boss) { applyBoss(c, boss); return next(); }
  return c.text('Unauthorized', 401);
}

/** Check if current context is boss-authenticated. */
export function isBossAuth(c: Context<{ Bindings: Env }>): boolean {
  return !!(c as AuthContext).bossId;
}

type AgentAuthRow = { id: string; key_id: AgentKeyId | null; agent_stale: number; key_stale: number };
let warnedMissingAgentKeys = false;

// Usage stamps move at most once a minute; D1 decides staleness on its own clock in the lookup.
const stale = (column: string) => `(${column} IS NULL OR ${column} <= datetime('now', '-1 minute'))`;

async function findAgent(db: D1Database, keyHash: string): Promise<AgentAuthRow | null> {
  try {
    // A revoked row must block the legacy fallback. Keep this bridge for the deploy only.
    return await db.prepare(`SELECT a.id, k.id AS key_id, ${stale('a.last_used_at')} AS agent_stale,
      ${stale('k.last_used_at')} AS key_stale
      FROM agent_keys k JOIN api_keys a ON a.id = k.agent_id WHERE k.key_hash = ? AND k.revoked_at IS NULL
      UNION ALL SELECT id, NULL AS key_id, ${stale('last_used_at')} AS agent_stale, 0 AS key_stale
      FROM api_keys WHERE key_hash = ?
      AND NOT EXISTS (SELECT 1 FROM agent_keys WHERE key_hash = ?) LIMIT 1`)
      .bind(keyHash, keyHash, keyHash).first<AgentAuthRow>();
  } catch (error: unknown) {
    if (!(error instanceof Error) || !error.message.includes('no such table: agent_keys')) throw error;
    if (!warnedMissingAgentKeys) {
      warnedMissingAgentKeys = true;
      console.warn('agent_keys table unavailable; using legacy agent authentication until migration 0045');
    }
    return db.prepare(`SELECT id, NULL AS key_id, ${stale('last_used_at')} AS agent_stale, 0 AS key_stale
      FROM api_keys WHERE key_hash = ?`)
      .bind(keyHash).first<AgentAuthRow>();
  }
}

async function resolveAgentAuth(c: AuthContext, keyHash: string): Promise<boolean> {
  const agent = await findAgent(c.env.DB, keyHash);
  if (!agent) return false;
  applyAgent(c, agent);
  return true;
}

function applyAgent(c: AuthContext, agent: AgentAuthRow): void {
  c.agentId = agent.id;
  c.agentKeyId = agent.key_id;
  if (agent.agent_stale) touchUsage(c, 'api_keys', 'last_used_at', agent.id);
  if (agent.key_id && agent.key_stale) touchUsage(c, 'agent_keys', 'last_used_at', agent.key_id, true);
}

function findBoss(db: D1Database, keyHash: string) {
  return db.prepare(`SELECT b.id, b.name, b.role, bt.id AS token_id, ${stale('bt.last_used_at')} AS token_stale,
    bt.client_id, ${stale('bc.last_seen_at')} AS client_stale FROM boss_tokens bt JOIN bosses b ON b.id = bt.boss_id
    LEFT JOIN boss_clients bc ON bc.id = bt.client_id
    WHERE b.archived_at IS NULL AND bt.token_hash = ? AND bt.revoked_at IS NULL AND bc.revoked_at IS NULL`)
    .bind(keyHash).first<{ id: string; name: string; role: string; token_id: string;
      token_stale: number; client_id: ClientId | null; client_stale: number }>();
}

/** Recheck the original credential without updating usage or mutating request identity. */
export function createAuthValidator(c: AuthContext): () => Promise<boolean> {
  const { agentId, bossId, bossTokenId, bossRole } = c;
  const token = extractToken(c);
  const keyHash = token ? hashApiKey(token) : null;
  return async () => {
    if (!keyHash) return false;
    if (agentId) return (await findAgent(c.env.DB, await keyHash))?.id === agentId;
    if (!bossId) return false;
    const boss = await findBoss(c.env.DB, await keyHash);
    return boss?.id === bossId && boss.token_id === bossTokenId && boss.role === bossRole;
  };
}

type UsageTable = 'api_keys' | 'agent_keys' | 'boss_tokens' | 'boss_clients';

/** Stamps a stale usage column after the response; the conditional SQL guards concurrent isolates. */
function touchUsage(c: AuthContext, table: UsageTable, column: 'last_used_at' | 'last_seen_at', id: string,
  revocable = false): void {
  c.executionCtx.waitUntil(c.env.DB.prepare(`UPDATE ${table} SET ${column} = datetime('now')
    WHERE id = ?${revocable ? ' AND revoked_at IS NULL' : ''} AND ${stale(column)}`).bind(id).run());
}

async function resolveBossAuth(c: AuthContext, keyHash: string): Promise<boolean> {
  const boss = await findBoss(c.env.DB, keyHash);
  if (!boss) return false;
  applyBoss(c, boss);
  return true;
}

type BossAuthRow = NonNullable<Awaited<ReturnType<typeof findBoss>>>;

function applyBoss(c: AuthContext, boss: BossAuthRow): void {
  if (boss.token_stale) touchUsage(c, 'boss_tokens', 'last_used_at', boss.token_id, true);
  if (boss.client_id && boss.client_stale) touchUsage(c, 'boss_clients', 'last_seen_at', boss.client_id, true);
  c.bossId = boss.id;
  c.bossTokenId = boss.token_id;
  c.clientId = boss.client_id;
  c.bossRole = boss.role;
  c.bossName = boss.name;
}
