// Merges paginated transcript data and associates decision replies across page boundaries.
// Depends on the message contract and shared decision classification.

import type { MessageResponse } from '$lib/api/types';
import { isDecision } from '$lib/decisions/decision';

export function mergeTranscript(
	existing: MessageResponse[], incoming: MessageResponse[]
): MessageResponse[] {
	const unique = new Map<string, MessageResponse>();
	for (const message of existing) unique.set(message.id, message);
	for (const message of incoming) unique.set(message.id, message);
	if (unique.size < 2) return [...unique.values()];
	const dated = Array.from(unique.values(), message => ({ message, time: Date.parse(message.created_at) }));
	dated.sort((a, b) => a.time - b.time);
	return dated.map(({ message }) => message);
}

export function linkDecisionReplies(messages: MessageResponse[]): MessageResponse[] {
	const replies = new Map<string, MessageResponse[]>();
	for (const message of messages) {
		if (!message.reply_to) continue;
		const thread = replies.get(message.reply_to) ?? [];
		thread.push(message);
		replies.set(message.reply_to, thread);
	}
	return messages.map((message) => {
		if (!isDecision(message)) return message;
		const children = replies.get(message.id) ?? [];
		return { ...message, replies: mergeTranscript(message.replies ?? [], children) };
	});
}
