// Fetches a sender's avatar image with no redirects, a byte cap counted while streaming, and a
// signature check, so a webhook post cannot make the Worker relay pages or read unbounded bodies.
// Exports readImage; depends only on fetch and the Streams API.

const MAX_BYTES = 1024 * 1024;
const TYPES: Record<string, string> = { 'image/png': 'png', 'image/jpeg': 'jpg', 'image/gif': 'gif', 'image/webp': 'webp' };

/** The first bytes each type must start with; WebP is RIFF….WEBP. */
function matchesSignature(bytes: Uint8Array, type: string): boolean {
  const starts = (...values: number[]) => values.every((value, index) => bytes[index] === value);
  switch (type) {
    case 'image/png': return starts(0x89, 0x50, 0x4e, 0x47);
    case 'image/jpeg': return starts(0xff, 0xd8, 0xff);
    case 'image/gif': return starts(0x47, 0x49, 0x46, 0x38);
    case 'image/webp': return starts(0x52, 0x49, 0x46, 0x46) && bytes[8] === 0x57 && bytes[9] === 0x45;
    default: return false;
  }
}

async function readCapped(body: ReadableStream<Uint8Array>): Promise<Uint8Array | null> {
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > MAX_BYTES) { await reader.cancel(); return null; }
    chunks.push(value);
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  return bytes;
}

/** An https image from another host, at most 1 MB, whose bytes match its declared type; else null. */
export async function readImage(url: string, ownHost: string):
  Promise<{ bytes: Uint8Array; type: string; extension: string } | null> {
  let source: URL;
  try { source = new URL(url); } catch { return null; }
  if (source.protocol !== 'https:' || source.host === ownHost) return null;
  const response = await fetch(source.toString(), { redirect: 'manual', signal: AbortSignal.timeout(5000) });
  const type = (response.headers.get('content-type') ?? '').split(';', 1)[0].trim().toLowerCase();
  if (response.status !== 200 || !TYPES[type] || !response.body) { await response.body?.cancel(); return null; }
  if (Number(response.headers.get('content-length') ?? '0') > MAX_BYTES) { await response.body.cancel(); return null; }
  const bytes = await readCapped(response.body);
  return bytes && bytes.byteLength > 0 && matchesSignature(bytes, type)
    ? { bytes, type, extension: TYPES[type] } : null;
}
