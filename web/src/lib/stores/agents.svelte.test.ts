// Exercise the derived agent index across refreshes, edits and client changes.
// Svelte store tests use a mocked API and do not contact the network.
import { afterEach, expect, it, vi } from 'vitest';
import { BossApiClient } from '$lib/api/client';
import { agentDirectory } from './agents.svelte';

afterEach(async () => {
	await agentDirectory.load(null);
	vi.restoreAllMocks();
});

it('shares one lookup per inventory and never leaks an earlier client into another', async () => {
	const client = new BossApiClient({ baseUrl: 'https://test.local', token: 'fixture' });
	const agent = { id: 'a', name: 'First', role: 'builder', last_used_at: null, created_at: '2026-10-01' };
	vi.spyOn(client, 'agents').mockResolvedValue({ agents: [agent] });
	await agentDirectory.load(client);
	const lookup = agentDirectory.byId;
	expect(lookup.get('a')?.name).toBe('First');
	expect(agentDirectory.byId).toBe(lookup);
	agentDirectory.update(client, 'a', { name: 'Updated' });
	expect(agentDirectory.byId.get('a')?.name).toBe('Updated');
	await agentDirectory.load(null);
	expect(agentDirectory.byId.size).toBe(0);
});
