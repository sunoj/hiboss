// Run the built CLI against a temporary publication and return its first error pointer.
// Shared by catalog parity suites. CARGO_TARGET_DIR selects the debug binary.
/// <reference types="node" />

import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const repositoryRoot = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const cliBinary = join(process.env.CARGO_TARGET_DIR ?? join(repositoryRoot, 'cli/target'), 'debug/hiboss');

export function cliResult(document: unknown): string {
  const directory = mkdtempSync(join(tmpdir(), 'hiboss-catalog-'));
  const file = join(directory, 'publication.json');
  writeFileSync(file, JSON.stringify(document));
  try {
    execFileSync(cliBinary, ['panel', 'validate', file], {
      cwd: repositoryRoot, env: process.env, stdio: ['ignore', 'pipe', 'pipe'], encoding: 'utf8',
    });
    return 'ok';
  } catch (error) {
    const stderr = typeof error === 'object' && error !== null && 'stderr' in error ? String(error.stderr) : '';
    const match = stderr.match(/Error: \S+ at (\/[^:]+):/);
    if (match?.[1] !== undefined) return match[1];
    throw new Error(`CLI validation did not report a pointer: ${stderr}`);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}
