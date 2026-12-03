import { describe, expect, it } from 'vitest';
import type { BossRecord } from '$lib/api/types';
import {
	hasAccess,
	roleLabel,
	withAccess
} from './access-helpers';

function boss(partial: Partial<BossRecord> & Pick<BossRecord, 'id'>): BossRecord {
	return {
		name: 'Boss',
		role: 'manager',
		agent_id: null,
		preferences: null,
		created_at: '2026-07-21T00:00:00Z',
		agent_ids: [],
		...partial
	};
}

describe('hasAccess', () => {
	it('checks agent_ids membership', () => {
		expect(hasAccess(boss({ id: 'b1', agent_ids: ['a1', 'a2'] }), 'a1')).toBe(true);
		expect(hasAccess(boss({ id: 'b1', agent_ids: ['a1'] }), 'a9')).toBe(false);
		expect(hasAccess(boss({ id: 'b1' }), 'a1')).toBe(false);
	});
});

describe('withAccess', () => {
	it('grants and revokes without mutating other bosses', () => {
		const bosses = [
			boss({ id: 'b1', agent_ids: ['a1'] }),
			boss({ id: 'b2', agent_ids: ['a1'] })
		];
		const granted = withAccess(bosses, 'b1', 'a2', true);
		expect(granted[0].agent_ids).toEqual(['a1', 'a2']);
		expect(granted[1].agent_ids).toEqual(['a1']);
		expect(bosses[0].agent_ids).toEqual(['a1']);

		const revoked = withAccess(granted, 'b1', 'a1', false);
		expect(revoked[0].agent_ids).toEqual(['a2']);
	});

	it('is idempotent on grant', () => {
		const bosses = [boss({ id: 'b1', agent_ids: ['a1'] })];
		expect(withAccess(bosses, 'b1', 'a1', true)[0].agent_ids).toEqual(['a1']);
	});
});

describe('role helpers', () => {
	it('labels known roles and preserves custom role names', () => {
		expect(roleLabel('admin')).toBe('Admin');
		expect(roleLabel('manager')).toBe('Manager');
		expect(roleLabel('viewer')).toBe('Viewer');
		expect(roleLabel('custom')).toBe('custom');
	});
});

it('retains the original access list when revoking the last grant', () => {
	const original = boss({ id: 'b1', agent_ids: ['a1'] });
	const [updated] = withAccess([original], 'b1', 'a1', false);
	expect(hasAccess(updated, 'a1')).toBe(false);
	expect(hasAccess(original, 'a1')).toBe(true);
});
