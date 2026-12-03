// Looks up declared binding paths and object properties in a panel state schema.
// Shared by component and summary validation.

export function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function schemaPaths(value: unknown, path = ''): string[] {
  if (!isRecord(value) || !isRecord(value.properties)) return path === '' ? [] : [path];
  const paths: string[] = [];
  for (const [name, child] of Object.entries(value.properties)) {
    const childPath = `${path}/${name.replaceAll('~', '~0').replaceAll('/', '~1')}`;
    paths.push(childPath, ...schemaPaths(child, childPath));
  }
  return paths;
}

export function schemaAtPath(value: unknown, path: readonly string[]): unknown {
  let current = value;
  for (const segment of path) {
    if (!isRecord(current) || !isRecord(current.properties)) return undefined;
    current = current.properties[segment];
  }
  return current;
}
