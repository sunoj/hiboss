// Groups a channel's recent embeds into message shapes (same sorted field labels) and counts how many
// embeds each template reads. Exports Shape, groupShapes, seenCount and titlePrefixOf; pure.
import type { DisplayedEmbed } from './displayed';
import { cutChars, cutUnits, extractRecord } from './extract';
import type { StoredMessage } from './history';
import { label, SPEC_LIMITS, type TemplateSpec } from './spec';

export interface Shape {
  titlePrefix: string;
  labels: string[];
  count: number;
  example: { title: string; fields: { name: string; value: string }[] };
  /** Every embed of the shape, for the proposal's local checks; never sent to a client or model. */
  embeds: DisplayedEmbed[];
}

export const MAX_SHAPES = 10;
const EXAMPLE_VALUE_MAX = 120;
const EXAMPLE_FIELDS_MAX = 25;

/** Lowercased labels in order, or null when one repeats (an ambiguous embed no template can read). */
function labelsOf(embed: DisplayedEmbed): string[] | null {
  const labels = embed.fields.map((field) => label(field.name));
  return new Set(labels).size === labels.length ? labels : null;
}

/** The longest common title prefix, cut back to a word boundary and to the spec's prefix limit. */
export function titlePrefixOf(titles: string[]): string {
  if (!titles.length) return '';
  // Compared on code points, so the common prefix never ends inside a surrogate pair.
  const all = titles.map((title) => Array.from(title.trim()));
  let length = all[0].length;
  for (const other of all.slice(1)) {
    let same = 0;
    while (same < length && same < other.length && all[0][same] === other[same]) same += 1;
    length = same;
  }
  const prefix = all[0].slice(0, length).join('');
  const whole = all.every((chars) => chars.length === length || /\s/.test(chars[length]));
  const cut = whole ? prefix : prefix.slice(0, Math.max(0, prefix.search(/\s\S*$/)));
  return cutUnits(cut, SPEC_LIMITS.prefix).trim();
}

function example(embed: DisplayedEmbed): Shape['example'] {
  const cut = (value: string) => cutChars(value, EXAMPLE_VALUE_MAX);
  return { title: cut(embed.title ?? ''), fields: embed.fields.slice(0, EXAMPLE_FIELDS_MAX)
    .map((field) => ({ name: cut(field.name), value: cut(field.value) })) };
}

/** Embeds a listed template already reads are left out, so a proposal is for an untemplated shape. */
export function groupShapes(messages: StoredMessage[], exclude: TemplateSpec[] = []): Shape[] {
  const groups = new Map<string, { labels: string[]; embeds: DisplayedEmbed[] }>();
  for (const message of messages) {
    for (const embed of message.embeds) {
      const labels = labelsOf(embed);
      if (!labels || exclude.some((spec) => extractRecord(spec, embed, message.receivedAt))) continue;
      const sorted = [...labels].sort();
      const key = sorted.join('\u001f');
      const group = groups.get(key) ?? { labels: sorted, embeds: [] };
      group.embeds.push(embed);
      groups.set(key, group);
    }
  }
  return [...groups.values()].sort((a, b) => b.embeds.length - a.embeds.length).slice(0, MAX_SHAPES)
    .map(({ labels, embeds }) => ({
      titlePrefix: titlePrefixOf(embeds.map((embed) => embed.title ?? '')),
      labels: labels.slice(0, EXAMPLE_FIELDS_MAX).map((name) => cutUnits(name, SPEC_LIMITS.label)),
      count: embeds.length, example: example(embeds[0]), embeds,
    }));
}

/** Embeds in these messages that the spec reads on its own (not first-template-wins). */
export function seenCount(spec: TemplateSpec | null, messages: StoredMessage[]): number {
  if (!spec) return 0;
  return messages.reduce((sum, message) => sum
    + message.embeds.filter((embed) => extractRecord(spec, embed, message.receivedAt)).length, 0);
}
