// Applies a boss's per-channel notify level (all / alerts / off) to an integration message's push.
// Exports NOTIFY_LEVELS, NotifyLevel, channelPushPriority; reads the class stamped at ingest.
// A message without a stamped class (agents, text-only senders) keeps its own priority.
import type { MessageRow, Priority } from '../types';
import { parseStoredJSON as readPreferences } from '../stored-json';

export const NOTIFY_LEVELS = ['all', 'alerts', 'off'] as const;
export type NotifyLevel = (typeof NOTIFY_LEVELS)[number];
/** A channel the boss never configured pushes alerts only. */
export const DEFAULT_NOTIFY_LEVEL: NotifyLevel = 'alerts';

const RANK: Record<Priority, number> = { low: 0, normal: 1, high: 2, critical: 3 };

/**
 * The priority a push uses, or null when the channel's level silences it. A delivered channel event is
 * never below `normal`, so a low-cap URL's alert still pushes; the sender's suppress flag always wins.
 */
export function channelPushPriority(message: Pick<MessageRow, 'metadata' | 'priority' | 'session_id'>,
  preferences: string | null | undefined): Priority | null {
  const stamped = stampedClass(message.metadata);
  const level = notifyLevel(preferences, message.session_id);
  if (!stamped) return level === 'off' && isIntegrationMessage(message.metadata) ? null : message.priority;
  if (stamped.suppressed || level === 'off') return null;
  if (level === 'alerts' && stamped.kind !== 'alert') return null;
  return RANK[message.priority] < RANK.normal ? 'normal' : message.priority;
}

export function notifyLevel(preferences: string | null | undefined, sessionId: string | null): NotifyLevel {
  const levels = readPreferences(preferences)?.channel_notify;
  if (!sessionId || !levels || typeof levels !== 'object' || Array.isArray(levels)) return DEFAULT_NOTIFY_LEVEL;
  const value = (levels as Record<string, unknown>)[sessionId];
  return NOTIFY_LEVELS.find((level) => level === value) ?? DEFAULT_NOTIFY_LEVEL;
}

interface StampedClass { kind: string; suppressed: boolean }

function parse(metadata: string | null): Record<string, unknown> | null {
  const value: unknown = readPreferences(metadata);
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null;
}

/** Only a webhook message carries a class the server stamped; any other source is ignored. */
function stampedClass(metadata: string | null): StampedClass | null {
  const parsed = parse(metadata);
  if (parsed?.source !== 'webhook') return null;
  const channel = parsed.channel;
  if (!channel || typeof channel !== 'object' || Array.isArray(channel)) return null;
  const { kind, suppressed } = channel as Record<string, unknown>;
  return typeof kind === 'string' ? { kind, suppressed: suppressed === true } : null;
}

function isIntegrationMessage(metadata: string | null): boolean {
  return parse(metadata)?.source === 'webhook';
}
