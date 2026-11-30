// Decodes successful order-fill embeds into exact ten-thousandths of a US dollar.
// Original Discord cards remain available when identifiers, units or amounts are ambiguous.
import type { DiscordEmbed, DiscordPayload } from '../integrations/discord-payload';

export interface Fill {
  chain: string;
  tx: string;
  order: string;
  provider: string;
  hour: string;
  net: number | null;
  candidates: Record<string, number> | null;
  template: string | null;
}

const hash = /^0x[0-9a-f]{64}$/i;
const link = /^\[(0x[0-9a-f]{64})\]\(https?:\/\/[^\s)]+\)$/i;
const title = /^Order Filled — ([\w -]{1,40}) \| .+ \| Profit (.+)$/u;

function reference(value = ''): string | null {
  const id = link.exec(value)?.[1] ?? value;
  return hash.test(id) ? id.toLowerCase() : null;
}

function units(value = ''): number | null {
  const parts = /^(-?)\$(\d{1,9})(?:\.(\d{1,4}))?$/.exec(value);
  if (!parts) return null;
  const absolute = Number(parts[2]) * 10_000 + Number((parts[3] ?? '').padEnd(4, '0'));
  return parts[1] ? -absolute : absolute;
}

function decode(embed: DiscordEmbed, now: string): Fill | null {
  const heading = title.exec(embed.title ?? '');
  if (!heading) return null;
  const fields = new Map<string, string>();
  for (const field of embed.fields) {
    const name = field.name.trim().toLowerCase();
    if (fields.has(name)) return null;
    fields.set(name, field.value.trim());
  }
  const tx = reference(fields.get('tx'));
  const order = reference(fields.get('order'));
  if (!tx || !order) return null;
  const reported = units(heading[2]);
  const named = units(fields.get('net'));
  const net = named === reported ? named : null;
  const candidates = Object.fromEntries([...fields].filter(([name, value]) =>
    /^[a-z][a-z 0-9_-]{0,39}$/.test(name) && reported !== null && units(value) === reported
  ).map(([name]) => [name, reported!]));
  const labels = [...fields.keys()].filter((name) => name !== 'builder').sort();
  const canMap = !fields.has('net') && Object.keys(candidates).length > 0
    && labels.every((name) => /^[a-z][a-z 0-9_-]{0,39}$/.test(name));
  return {
    chain: heading[1].trim().toLowerCase(), tx, order,
    provider: fields.get('provider') || 'Unknown', hour: (embed.timestamp ?? now).slice(0, 13),
    net, candidates: canMap ? candidates : null, template: canMap ? JSON.stringify(labels) : null,
  };
}

export function decodeFills(payload: DiscordPayload, now: string): Fill[] {
  if (payload.truncated) return [];
  return payload.embeds.flatMap((embed) => {
    const fill = decode(embed, now);
    return fill ? [fill] : [];
  });
}
