// Finds hiboss-card fences in message Markdown exactly as the native Markdown parser does,
// and replaces each card with a one-line placeholder for surfaces that show plain text.
// Exports scanCardFences, CardFence and cardPlaceholderText. Dependencies: none.

export const CARD_FENCE_INFO = 'hiboss-card';

/** One fence whose first info word is `hiboss-card`, in source order. */
export interface CardFence {
  /** The lines between the opening and closing fence, joined with "\n". */
  readonly body: string;
  /** Index of the opening line in the scanned lines. */
  readonly startLine: number;
  /** Index of the closing line, or null when the details end inside the fence. */
  readonly endLine: number | null;
}

// Swift's CharacterSet.newlines and .whitespaces, so both sides see the same lines and fences.
const NEWLINES = /\r\n|[\n\u000B\u000C\r\u0085\u2028\u2029]/u;
const EDGE_SPACE = /^[\t\p{Zs}]+|[\t\p{Zs}]+$/gu;

function trim(line: string): string {
  return line.replace(EDGE_SPACE, '');
}

export function splitLines(source: string): string[] {
  return source.split(NEWLINES);
}

function firstInfoWord(trimmed: string): string {
  return trim(trimmed.slice(3)).split(/[\s\p{Zs}]+/u)[0] ?? '';
}

/** Every card fence, closed or not; a closed fence of another kind hides what it contains. */
export function scanCardFences(source: string): CardFence[] {
  const lines = splitLines(source);
  const fences: CardFence[] = [];
  let marker: string | null = null;
  let isCard = false;
  let start = 0;
  for (let index = 0; index < lines.length; index += 1) {
    const trimmed = trim(lines[index] ?? '');
    if (marker !== null) {
      if (!trimmed.startsWith(marker)) continue;
      if (isCard) fences.push({ body: lines.slice(start + 1, index).join('\n'), startLine: start, endLine: index });
      marker = null;
    } else if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      marker = trimmed.slice(0, 3);
      isCard = firstInfoWord(trimmed) === CARD_FENCE_INFO;
      start = index;
    }
  }
  if (marker !== null && isCard) fences.push({ body: lines.slice(start + 1).join('\n'), startLine: start, endLine: null });
  return fences;
}

/** The details with each closed card replaced by `[card: <label>]`, for previews and push text. */
export function cardPlaceholderText(source: string, label: (body: string) => string | null): string {
  const fences = scanCardFences(source).filter((fence) => fence.endLine !== null);
  if (fences.length === 0) return source;
  const lines = splitLines(source);
  const out: string[] = [];
  let next = 0;
  for (const fence of fences) {
    out.push(...lines.slice(next, fence.startLine));
    const name = label(fence.body);
    out.push(name ? `[card: ${name}]` : '[card]');
    next = (fence.endLine ?? lines.length - 1) + 1;
  }
  out.push(...lines.slice(next));
  return out.join('\n');
}
