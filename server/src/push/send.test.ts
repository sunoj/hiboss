// Verifies shared alert/resolution failure diagnostics without exposing device credentials.
// Uses existing notification fixtures and mocked provider results; no network requests.
import { env } from 'cloudflare:test';
import { afterEach, beforeAll, expect, it, vi } from 'vitest';
import { seedDatabase } from '../test-helpers';
import * as apns from '../apns';
import * as relay from './relay';
import { sendDevicePush, sendDeviceResolution, type PushDevice } from './send';

const device: PushDevice = { boss_id: 'boss', device_token: 'abcdef12'.repeat(8),
  bundle_id: 'ai.hiboss.app', environment: 'sandbox' };
const payload: apns.ApnsPayload = { aps: { alert: { title: 'Test', body: 'Test' },
  'interruption-level': 'active', 'thread-id': 'test' } };
const resolution = { id: 'ask', status: 'expired' } as const;
const senders = [
  (target: PushDevice) => sendDevicePush(env, target, payload),
  (target: PushDevice) => sendDeviceResolution(env, target, resolution),
];
beforeAll(async () => { await seedDatabase(); });
afterEach(() => vi.restoreAllMocks());

it.each(senders)('logs failed direct sends with only a token prefix', async send => {
  vi.spyOn(apns, 'hasApnsConfig').mockReturnValue(true);
  vi.spyOn(apns, 'sendPush').mockResolvedValue({ ok: false, prune: false, reason: 'TooManyRequests' });
  vi.spyOn(apns, 'sendApnsRequest').mockResolvedValue({ ok: false, prune: false, reason: 'TooManyRequests' });
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
  await expect(send(device)).resolves.toMatchObject({ ok: false });
  expect(warn).toHaveBeenCalledExactlyOnceWith('Push failed', { reason: 'TooManyRequests',
    transport: 'direct', environment: 'sandbox', token_prefix: 'abcdef12' });
});

it.each(senders)('logs thrown relay failures with credentials redacted', async send => {
  const target = { ...device, device_token: 'relay:private-handle', relay_handle: 'private-handle',
    push_key: 'private-key' };
  vi.spyOn(apns, 'hasApnsConfig').mockReturnValue(false);
  const error = new Error(`network ${target.device_token} ${target.push_key} ${target.relay_handle}`);
  vi.spyOn(relay, 'sendRelay').mockRejectedValue(error);
  vi.spyOn(relay, 'sendRelayResolution').mockRejectedValue(error);
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
  await expect(send(target)).rejects.toBe(error);
  expect(warn).toHaveBeenCalledExactlyOnceWith('Push failed', { reason: 'network [redacted] [redacted] [redacted]',
    transport: 'relay', environment: 'sandbox', token_prefix: null });
});

it('logs no full short token and no client-supplied bundle id', async () => {
  const target = { ...device, device_token: 'abcdef12', bundle_id: 'abcdef12.app' };
  vi.spyOn(apns, 'hasApnsConfig').mockReturnValue(true);
  vi.spyOn(apns, 'sendPush').mockResolvedValue({ ok: false, prune: false, reason: 'TooManyRequests' });
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
  await sendDevicePush(env, target, payload);
  expect(warn).toHaveBeenCalledExactlyOnceWith('Push failed', expect.objectContaining({ token_prefix: null }));
  expect(JSON.stringify(warn.mock.calls)).not.toContain('abcdef12');
});

it('logs unavailable transports', async () => {
  vi.spyOn(apns, 'hasApnsConfig').mockReturnValue(false);
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
  const off = { ...env, PUSH_RELAY_URL: 'off' };
  await sendDeviceResolution(off, device, resolution);
  await sendDevicePush(off, device, payload);
  expect(warn).toHaveBeenCalledTimes(2);
  expect(warn).toHaveBeenCalledWith('Push failed', expect.objectContaining({
    reason: 'push transport unavailable', transport: 'none' }));
});

async function outcomes(messageId: string) {
  const rows = await env.DB.prepare('SELECT boss_id, device, environment, transport, ok, reason, pruned FROM push_outcomes WHERE message_id = ? ORDER BY rowid')
    .bind(messageId).all();
  return rows.results;
}

it('records a message push outcome per device, success and failure alike', async () => {
  vi.spyOn(apns, 'hasApnsConfig').mockReturnValue(true);
  vi.spyOn(apns, 'sendPush').mockResolvedValueOnce({ ok: true, prune: false })
    .mockResolvedValueOnce({ ok: false, prune: false, reason: 'TooManyRequests' });
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  const message = { ...payload, messageId: 'msg-outcome' };
  await sendDevicePush(env, device, message);
  await sendDevicePush(env, { ...device, environment: 'production' }, message);
  expect(await outcomes('msg-outcome')).toEqual([
    { boss_id: 'boss', device: 'abcdef12', environment: 'sandbox', transport: 'direct', ok: 1, reason: null, pruned: 0 },
    { boss_id: 'boss', device: 'abcdef12', environment: 'production', transport: 'direct', ok: 0, reason: 'TooManyRequests', pruned: 0 },
  ]);
});

it('records a thrown push with credentials redacted, and no row without a message', async () => {
  const target = { ...device, device_token: 'relay:private-handle', relay_handle: 'private-handle', push_key: 'private-key' };
  vi.spyOn(apns, 'hasApnsConfig').mockReturnValue(false);
  vi.spyOn(relay, 'sendRelay').mockRejectedValue(new Error('network private-handle private-key'));
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  await expect(sendDevicePush(env, target, { ...payload, messageId: 'msg-thrown' })).rejects.toThrow();
  await expect(sendDevicePush(env, target, payload)).rejects.toThrow();
  expect(await outcomes('msg-thrown')).toEqual([
    { boss_id: 'boss', device: null, environment: 'sandbox', transport: 'relay', ok: 0, reason: 'network [redacted] [redacted]', pruned: 0 },
  ]);
  const total = await env.DB.prepare("SELECT COUNT(*) AS n FROM push_outcomes WHERE message_id NOT IN ('msg-thrown', 'msg-outcome')").first<{ n: number }>();
  expect(total?.n).toBe(0);
});
