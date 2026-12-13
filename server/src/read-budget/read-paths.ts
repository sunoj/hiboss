// Registry of every repeated D1 read path with its per-call rows-read budget and its driver.
// Exports READ_PATHS; a call is one idle poll (loops), one request (endpoints) or one run (cron).
// Depends on the drivers, the production-shaped seed identities, and the scheduled entry points.

import { env } from 'cloudflare:test';
import { settleSilentPanels } from '../panels/lifecycle/settlement';
import { handleScheduled } from '../scheduled';
import { accessDigest } from '../routes/session-list';
import { repairPanelRooms } from '../panels/lifecycle/repair';
import type { Env } from '../types';
import { driveRequest, driveStream, driveTask, type Measurement } from './drive';
import { AGENT_KEYS, BOSS_TOKEN, PENDING_ASK, STREAM_SESSION, WEBHOOK_PATH } from './seed';

export interface ReadPath {
  id: string;
  kind: 'loop' | 'endpoint' | 'cron';
  /** Max rows read per call. */
  budget: number;
  /** Loops only: max rows read while connecting, through the first poll. */
  connectBudget?: number;
  /** Endpoints only: max D1 statements per request, so a per-row lookup (N+1) fails the gate. */
  statementBudget?: number;
  /** Growth with history is allowed only up to `ceiling` rows per call at the 2N fixture. */
  exemption?: { ceiling: number; reason: string };
  /** The production `d1 insights` statement this path issues, for the watch script's report. */
  insight: string;
  measure: () => Promise<Measurement>;
}

const POLLS = 5;
const boss = { Authorization: `Bearer ${BOSS_TOKEN}` };
const agent = (index: number) => ({ Authorization: `Bearer ${AGENT_KEYS[index]}` });
const get = (path: string, headers: Record<string, string>) => () =>
  new Request(`http://localhost${path}`, { headers });
const stream = (path: string, headers: Record<string, string>) => () => driveStream(get(path, headers), POLLS);
const roomStub = {
  idFromName: (name: string) => name,
  get: () => ({ fetch: async () => new Response(null, { status: 204 }) }),
};

export const READ_PATHS: ReadPath[] = [
  { id: 'agent-stream', kind: 'loop', budget: 20, connectBudget: 30,
    insight: 'agent SSE poll (messages.created_at >= ? AND agent/target branches)',
    measure: stream('/api/messages/stream', agent(1)) },
  { id: 'agent-session-stream', kind: 'loop', budget: 20, connectBudget: 30,
    insight: 'agent SSE poll, session-scoped variant',
    measure: stream(`/api/messages/stream?session=${STREAM_SESSION}`, agent(0)) },
  { id: 'agent-reply-long-poll', kind: 'loop', budget: 20, connectBudget: 30,
    insight: 'POST /api/messages/:id/poll (message by id + replies by reply_to)',
    measure: () => driveStream(() => new Request(`http://localhost/api/messages/${PENDING_ASK}/poll?timeout=60`,
      { method: 'POST', headers: agent(0) }), POLLS) },
  { id: 'boss-message-stream', kind: 'loop', budget: 100, connectBudget: 300,
    insight: 'boss SSE poll (agent_to_boss sent since cursor)',
    measure: stream('/api/boss/stream', boss) },
  { id: 'boss-option-stream', kind: 'loop', budget: 100, connectBudget: 300,
    insight: 'option stream active options (agent_id IN … AND expires_at > ?) and recent resolutions',
    measure: stream('/api/boss/stream?options=true', boss) },
  { id: 'boss-feed-stream', kind: 'loop', budget: 150, connectBudget: 300,
    insight: 'feed poll (rowid IN agent branch UNION ALL target branch, updated_at >= ?)',
    measure: stream('/api/boss/stream?feed=true', boss) },
  { id: 'boss-required-input-stream', kind: 'loop', budget: 150, connectBudget: 400,
    insight: 'pending-input scan on connect, then changed + tracked rows per poll',
    measure: stream('/api/boss/stream?inputs=true', boss) },
  { id: 'session-event-stream', kind: 'loop', budget: 20, connectBudget: 60,
    insight: 'session_events MIN(sequence) + events after cursor',
    measure: stream(`/api/sessions/${STREAM_SESSION}/stream?after=999999999`, boss) },
  { id: 'panels-list', kind: 'endpoint', budget: 300, statementBudget: 6,
    insight: 'GET /api/panels (panels JOIN api_keys LEFT JOIN sessions/panel_preferences ORDER BY created_at DESC)',
    measure: () => driveRequest(get('/api/panels?limit=50', boss)) },
  { id: 'panels-active-list', kind: 'endpoint', budget: 100, statementBudget: 6,
    insight: 'GET /api/panels?active=true (active partial index; history never enters the result)',
    measure: () => driveRequest(get('/api/panels?active=true', boss)) },
  // Refreshed by the apps' agent avatar stores: hundreds of calls a day.
  { id: 'boss-agents', kind: 'endpoint', budget: 150, statementBudget: 8,
    insight: 'GET /api/boss/agents (api_keys by id + loose index scan of each agent\'s distinct projects)',
    measure: () => driveRequest(get('/api/boss/agents', boss)) },
  // The history first page of every app and the web console carries a total.
  { id: 'boss-messages-page', kind: 'endpoint', budget: 1_600, statementBudget: 8,
    insight: 'GET /api/boss/messages?direction=all (message_counts total + indexed page)',
    measure: () => driveRequest(get('/api/boss/messages?direction=all&limit=50', boss)) },
  { id: 'boss-inbox-page', kind: 'endpoint', budget: 1_500, statementBudget: 8,
    insight: 'GET /api/boss/messages (agent_to_boss: message_counts total + idx_messages_boss_page)',
    measure: () => driveRequest(get('/api/boss/messages?limit=50', boss)) },
  // Opening a card in the apps: every sequential statement is a round trip to D1.
  { id: 'panel-detail', kind: 'endpoint', budget: 60, statementBudget: 6,
    insight: 'GET /api/panels/:id (panel, definition and preference in one joined statement)',
    measure: () => driveRequest(get('/api/panels/rb-live-p-0', boss)) },
  { id: 'message-detail-by-prefix', kind: 'endpoint', budget: 100,
    insight: 'GET /api/boss/messages/:id (messages.id range seek for a full id or a prefix)',
    measure: () => driveRequest(get('/api/boss/messages/rb-m-5', boss)) },
  { id: 'sessions-delta', kind: 'endpoint', budget: 100, statementBudget: 8,
    insight: 'GET /api/boss/sessions?include_inactive=true&updated_after= (idx_sessions_agent_updated + removals)',
    measure: async () => {
      const agents = await env.DB.prepare('SELECT id FROM api_keys').all<{ id: string }>();
      const cursor = `${new Date().toISOString().slice(0, 19).replace('T', ' ')}~${
        await accessDigest(agents.results.map(row => row.id))}`;
      return driveRequest(get(`/api/boss/sessions?include_inactive=true&updated_after=${encodeURIComponent(cursor)}`, boss));
    } },
  // Polled by the apps for a webhook session's header charts.
  { id: 'channel-records', kind: 'endpoint', budget: 100, statementBudget: 8,
    insight: 'Session access, active templates with their last record hour, and indexed hourly rows for the 24-hour window',
    measure: () => driveRequest(get('/api/sessions/rb-webhook-session/records', boss)) },
  // Refreshed by the apps on activation and on every new alert: the sidebar's handled state per channel.
  { id: 'channel-alerts', kind: 'endpoint', budget: 100, statementBudget: 6,
    insight: 'GET /api/boss/channel-alerts (integration sessions, watermarks and handled rows by boss, unhandled '
      + 'alerts of the last 7 days via the partial idx_messages_channel_alerts)',
    measure: () => driveRequest(get('/api/boss/channel-alerts', boss)) },
  // Opened from channel settings: the templates and their matches in the last 200 messages.
  { id: 'channel-templates', kind: 'endpoint', budget: 400, statementBudget: 8,
    insight: 'GET /api/sessions/:id/templates (templates by session + last 200 webhook messages via idx_messages_agent_page)',
    measure: () => driveRequest(get('/api/sessions/rb-webhook-session/templates', boss)) },
  // Externally driven: a misconfigured CI loop can make it hot, so its reads and statements are capped.
  { id: 'discord-webhook-post', kind: 'endpoint', budget: 40, statementBudget: 14,
    insight: 'POST /api/webhooks/:id/:token (agent_webhooks by id, rate window upsert, active templates by session, '
      + 'stored identities by primary key, app-only send; each record insert reads its message row, the template '
      + 'and at most 24 admitted series of its day by primary key in channel_record_series)',
    measure: () => driveRequest(() => new Request(`http://localhost${WEBHOOK_PATH}`, { method: 'POST',
      headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ embeds: [{ title: 'Deploy finished',
        fields: [{ name: 'service', value: 'api' }, { name: 'build', value: String(Date.now()) },
          { name: 'duration', value: '42.5 s' }] }] }) })) },
  { id: 'interaction-requests', kind: 'endpoint', budget: 100,
    insight: 'GET /api/interaction-requests (open questionnaires for the boss)',
    measure: () => driveRequest(get('/api/interaction-requests', boss)) },
  { id: 'cron-every-5-min', kind: 'cron', budget: 100,
    insight: 'scheduled: expiry sweep, app-only delivery queue, pairing/sign-in cleanup, panel repair',
    measure: () => driveTask(async (env: Env) => {
      await handleScheduled(env, 30);
      await repairPanelRooms({ ...env, PANEL_ROOM: roomStub } as unknown as Env);
    }) },
  { id: 'boss-session-notes', kind: 'endpoint', budget: 300, statementBudget: 10,
    insight: 'GET /api/boss/sessions/:id/notes with replies and image metadata',
    measure: () => driveRequest(get(`/api/boss/sessions/${STREAM_SESSION}/notes`, boss)) },
  { id: 'agent-session-notes', kind: 'endpoint', budget: 300, statementBudget: 8,
    insight: 'GET /api/sessions/:id/notes with pending notes and image metadata',
    measure: () => driveRequest(get(`/api/sessions/${STREAM_SESSION}/notes`, agent(0))) },
  { id: 'panel-requests', kind: 'endpoint', budget: 120, statementBudget: 8,
    insight: 'GET /api/panels/:id/requests with current definitions and submissions',
    measure: () => driveRequest(get('/api/panels/rb-live-p-0/requests', boss)) },
  { id: 'cron-hourly', kind: 'cron', budget: 150,
    insight: 'scheduled first five minutes of the hour: checks abandoned asks and silent panels',
    measure: () => driveTask((env: Env) => handleScheduled(env, 2)) },
];
