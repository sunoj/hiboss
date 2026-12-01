// Verifies the per-channel notify gate: which integration messages push at which priority.
// Covers the alerts-only default, the normal floor for low-cap URLs, off, all, suppress and unstamped messages.
import { describe, expect, it } from 'vitest';
import type { MessageRow, Priority } from '../types';
import { prepareBossPush } from './boss-payload';
import { channelPushPriority } from './channel-notify';

type Gated = Pick<MessageRow, 'metadata' | 'priority' | 'session_id'>;

function webhook(kind: string | null, priority: Priority = 'low', suppressed = false): Gated {
  const metadata: Record<string, unknown> = { source: 'webhook', content: 'Executor gas balance low' };
  if (kind) metadata.channel = { kind, severity: kind === 'alert' ? 'warning' : null, suppressed };
  return { metadata: JSON.stringify(metadata), priority, session_id: 'channel-1' };
}

const level = (value: string) => JSON.stringify({ channel_notify: { 'channel-1': value, 'channel-2': 'off' } });

describe('channelPushPriority', () => {
  it('pushes only alerts by default, never below normal', () => {
    expect(channelPushPriority(webhook('alert'), null)).toBe('normal');
    expect(channelPushPriority(webhook('alert', 'high'), null)).toBe('high');
    expect(channelPushPriority(webhook('status'), null)).toBeNull();
    expect(channelPushPriority(webhook('record'), null)).toBeNull();
  });

  it('never pushes a record at level alerts, even from a high-cap URL', () => {
    expect(channelPushPriority(webhook('record', 'high'), level('alerts'))).toBeNull();
    expect(channelPushPriority(webhook('record', 'critical'), null)).toBeNull();
  });

  it('pushes every classified event at level all, and nothing at level off', () => {
    expect(channelPushPriority(webhook('status'), level('all'))).toBe('normal');
    expect(channelPushPriority(webhook('record', 'high'), level('all'))).toBe('high');
    expect(channelPushPriority(webhook('alert'), level('off'))).toBeNull();
    expect(channelPushPriority(webhook(null, 'normal'), level('off'))).toBeNull();
  });

  it('lets the sender suppress flag win over every level', () => {
    expect(channelPushPriority(webhook('alert', 'low', true), level('all'))).toBeNull();
  });

  it('keeps the priority tier for text-only webhooks and for agents', () => {
    expect(channelPushPriority(webhook(null, 'normal'), null)).toBe('normal');
    expect(channelPushPriority(webhook(null, 'low'), level('all'))).toBe('low');
    const agent = { metadata: JSON.stringify({ source: 'api' }), priority: 'low' as Priority, session_id: 'channel-1' };
    expect(channelPushPriority(agent, level('off'))).toBe('low');
  });

  it('ignores a class on a message that did not come from a webhook', () => {
    const forged = { metadata: JSON.stringify({ source: 'api', channel: { kind: 'status', suppressed: true } }),
      priority: 'critical' as Priority, session_id: 'channel-1' };
    expect(channelPushPriority(forged, null)).toBe('critical');
  });

  it('reads the level of this channel only, and ignores unknown values', () => {
    expect(channelPushPriority({ ...webhook('status'), session_id: 'channel-2' }, level('all'))).toBeNull();
    expect(channelPushPriority(webhook('status'), level('loud'))).toBeNull();
  });
});

describe('prepareBossPush with a channel level', () => {
  const row: MessageRow = {
    id: 'message-1', agent_id: 'integration-1', direction: 'agent_to_boss', mode: 'async', channel: 'api',
    body: 'Executor gas balance low', status: 'sent', reply_to: null, priority: 'low', type: 'text',
    target_agent_id: null, target_session_id: null, session_id: 'channel-1', idempotency_key: null,
    metadata: webhook('alert').metadata, created_at: '2026-11-30T10:00:00Z', updated_at: '2026-11-30T10:00:00Z',
  };

  it('delivers a low-cap alert as a normal push and drops a status event', () => {
    expect(prepareBossPush(row, 'Billing Bot', null, 'boss-1', null)?.apnsPriority).toBe('5');
    expect(prepareBossPush({ ...row, metadata: webhook('status').metadata }, 'Billing Bot', null, 'boss-1', null))
      .toBeNull();
  });
});
