// Parses incremental server-sent event chunks for a single MCP connection.
// Only explicit message events are forwarded, with backpressure from the receiver.

export function makeParser(onMessage: (raw: string) => Promise<void>) {
  const fragments: string[] = [];
  const data: string[] = [];
  let event = '';

  return async (chunk: string): Promise<void> => {
    let start = 0;
    while (start < chunk.length) {
      const end = chunk.indexOf('\n', start);
      if (end === -1) {
        fragments.push(chunk.slice(start));
        return;
      }
      let line = chunk.slice(start, end);
      start = end + 1;
      // A split line is assembled once, regardless of how many packets it spans.
      if (fragments.length) {
        fragments.push(line);
        line = fragments.join('');
        fragments.length = 0;
      }
      if (line.endsWith('\r')) line = line.slice(0, -1);
      if (line.startsWith('event:')) event = line.slice(6).trim();
      else if (line.startsWith('data:')) {
        data.push(line.slice(line[5] === ' ' ? 6 : 5));
      } else if (line === '') {
        const raw = event === 'message' ? data.join('\n') : '';
        event = '';
        data.length = 0;
        if (raw) await onMessage(raw);
      }
    }
  };
}
