// Exercises the project, search and status groups shown in the session directory.
// Uses the same grouping function as the addressable Sessions route.
import { expect, it } from 'vitest';
import type { SessionResponse } from '$lib/api/types';
import { groupSessions } from './groupSessions';

function session(partial: Partial<SessionResponse> & Pick<SessionResponse, 'id'>): SessionResponse {
	return {
		label: null,
		branch: null,
		cwd: null,
		status: 'idle',
		status_text: null,
		agent_name: null,
		last_seen_at: '2026-07-21T00:00:00Z',
		started_at: null,
		...partial
	};
}

const sessions = [
	session({ id: 'a', project_slug: 'app', branch: 'Main', status: 'working' }),
	session({ id: 'b', project_slug: 'api', label: 'Deploy', status: 'completed' }),
	session({ id: 'c', project_slug: 'app', agent_name: 'Builder', status: 'waiting' }),
	session({ id: 'd', status: 'custom' })
];

it('restricts results to the requested project before searching', () => {
	expect(groupSessions(sessions, new Set(), 'api', 'main').visible).toEqual([]);
	expect(groupSessions(sessions, new Set(), 'app', '').visible).toEqual([sessions[0], sessions[2]]);
});

it.each([['  mAIN ', 'a'], ['deploy', 'b'], ['build', 'c'], ['API', 'b']])(
	'finds matching directory fields for %s', (search, id) => {
		expect(groupSessions(sessions, new Set(), null, search).visible.map((row) => row.id)).toEqual([id]);
	}
);

it('assigns each visible session once, giving required inputs precedence', () => {
	const { groups } = groupSessions(sessions, new Set(['a', 'b']), null, ' ');
	expect(groups.map(({ label, rows }) => [label, rows.map(({ id }) => id)])).toEqual([
		['console.needs', ['a', 'b']], ['console.workingNow', []],
		['session.idle', ['c', 'd']], ['session.completed', []]
	]);
});

it('shows working and completed sessions in their own sections after inputs settle', () => {
	const { groups } = groupSessions(sessions, new Set(), null, '');
	expect(groups.map(({ rows }) => rows.map(({ id }) => id))).toEqual([[], ['a'], ['c', 'd'], ['b']]);
});
