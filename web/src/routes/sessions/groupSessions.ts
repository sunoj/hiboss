// Filters the session directory and partitions its rows in display order.
// The required-input set takes precedence over each session's reported status.
import type { SessionResponse } from '$lib/api/types';

export function groupSessions(
	sessions: readonly SessionResponse[],
	needs: ReadonlySet<string | null | undefined>,
	project: string | null,
	search: string
) {
	const query = search.trim().toLowerCase();
	const visible = sessions.filter((session) =>
		(!project || project === session.project_slug) && (!query ||
			[session.label, session.project_slug, session.branch, session.agent_name]
				.some((value) => value?.toLowerCase().includes(query)))
	);
	const sections = ['console.needs', 'console.workingNow', 'session.idle', 'session.completed'] as const;
	const buckets: Record<typeof sections[number], SessionResponse[]> = {
		'console.needs': [], 'console.workingNow': [], 'session.idle': [], 'session.completed': []
	};
	for (const session of visible) {
		if (needs.has(session.id)) buckets['console.needs'].push(session);
		else if (session.status === 'working') buckets['console.workingNow'].push(session);
		else if (session.status === 'completed') buckets['session.completed'].push(session);
		else buckets['session.idle'].push(session);
	}
	return { visible, groups: sections.map((label) => ({ label, rows: buckets[label] })) };
}
