// The reasons a boss can give for closing an ask without choosing an option.
// Exports the reason list, the canonical reply body per reason, and a parser; pure.
// Clients sign the canonical body, so HibossKit keeps the same strings.

export const DISMISS_REASONS = ['skip', 'none_fit', 'not_applicable'] as const;
export type DismissReason = typeof DISMISS_REASONS[number];

/** English bodies: agents and older clients read them as plain text, so none reads as a choice. */
export const DISMISS_BODIES: Readonly<Record<DismissReason, string>> = {
  skip: 'Dismissed without an answer: the boss chose not to answer. No option was chosen.',
  none_fit: 'Dismissed without an answer: none of the options fit. No option was chosen.',
  not_applicable: 'Dismissed without an answer: the question no longer applies. No option was chosen.',
};

export function parseDismissReason(value: unknown): DismissReason | null {
  return DISMISS_REASONS.find((reason) => reason === value) ?? null;
}
