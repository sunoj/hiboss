// Check transcript merge cost, deduplication and stable timestamp ties.
// Fixtures represent overlapping pages and decision replies from a later refresh.
import { expect, it, vi } from 'vitest';
import type { MessageResponse } from '$lib/api/types';
import { linkDecisionReplies, mergeTranscript } from './transcript';

function message(id: string, order: number): MessageResponse {
	const stamp = new Date(1_750_000_000_000 + order).toISOString();
	return {
		id, agent_id: 'a', direction: 'agent_to_boss', mode: 'async', channel: 'api', body: id,
		status: 'sent', reply_to: null, priority: 'normal', type: null, metadata: null,
		created_at: stamp, updated_at: stamp
	};
}

it('parses each unique message timestamp at most once across overlapping pages', () => {
	const page = Array.from({ length: 512 }, (_, i) => message(String(i), (i * 73) % 512));
	const parse = vi.spyOn(Date, 'parse');
	try {
		const rows = mergeTranscript(page, page.slice(-50));
		expect(rows).toHaveLength(512);
		expect(parse.mock.calls.length).toBeLessThanOrEqual(rows.length);
		expect(rows.map(row => row.created_at)).toEqual(page.map(row => row.created_at).sort());
	} finally {
		parse.mockRestore();
	}
});

it('keeps original positions for ties and replaces stale replies with the refreshed record', () => {
	const first = message('first', 3);
	const second = message('second', 3);
	const refreshed = { ...first, body: 'updated', reply_to: 'root' };
	const root = { ...message('root', 1), mode: 'blocking' as const, replies: [first, second] };
	expect(linkDecisionReplies([root, refreshed])[0].replies).toEqual([refreshed, second]);
	expect(first.body).toBe('first');
});
