// Pure helpers for the guided HiBoss Cloudflare server setup script.
// Exports parsers for Wrangler output, wrangler.toml patching, and next-step formatting.
// Dependencies: none (pure Node ESM).

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PLACEHOLDER_ID = '<your-d1-database-id>';

export function parseMajorNodeVersion(versionString) {
  const match = String(versionString || '').match(/^v?(\d+)/);
  return match ? Number(match[1]) : 0;
}

export function extractConfiguredDatabaseId(tomlText) {
  const match = String(tomlText || '').match(/^\s*database_id\s*=\s*"([^"]+)"/m);
  if (!match) return null;
  const value = match[1].trim();
  if (!value || value === PLACEHOLDER_ID || value.includes('<')) return null;
  return value;
}

export function patchDatabaseId(tomlText, databaseId) {
  if (!UUID_RE.test(databaseId)) {
    throw new Error(`Invalid D1 database_id: ${databaseId}`);
  }
  const pattern = /^(\s*database_id\s*=\s*)"[^"]*"/m;
  if (!pattern.test(tomlText)) {
    throw new Error('Could not find database_id in server/wrangler.toml');
  }
  return tomlText.replace(pattern, `$1"${databaseId}"`);
}

export function findD1DatabaseIdFromList(jsonText, databaseName = 'hiboss-db') {
  try {
    const parsed = JSON.parse(jsonText);
    if (!Array.isArray(parsed)) return null;
    const found = parsed.find((entry) => entry && entry.name === databaseName);
    const id = found?.uuid || found?.id;
    return id && UUID_RE.test(id) ? id : null;
  } catch {
    return null;
  }
}

export function extractD1DatabaseIdFromCreate(outputText) {
  const text = String(outputText || '');
  const quoted = text.match(/database_id\s*=\s*"([0-9a-f-]{36})"/i);
  if (quoted && UUID_RE.test(quoted[1])) return quoted[1];
  const anyUuid = text.match(/\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b/i);
  return anyUuid ? anyUuid[1] : null;
}

export function extractWorkerUrl(deployOutput) {
  const text = String(deployOutput || '');
  const matches = text.match(/https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)*\.workers\.dev\b/gi);
  if (!matches || matches.length === 0) return null;
  return matches[matches.length - 1].replace(/\/+$/, '');
}

export function isAlreadyExistsError(outputText) {
  return /already exists|duplicate|10004/i.test(String(outputText || ''));
}

export function hasNamedSecret(secretListJson, secretName) {
  try {
    const parsed = JSON.parse(secretListJson);
    if (!Array.isArray(parsed)) return false;
    return parsed.some((entry) => entry && entry.name === secretName);
  } catch {
    return false;
  }
}

export function formatNextSteps({ serverUrl, secretConfigured, generatedSecret, hasCli }) {
  const url = serverUrl || 'https://hiboss-server.<your-subdomain>.workers.dev';
  const lines = [
    '',
    'HiBoss server is deployed!',
    `  Server & Web Console: ${url}`,
    '',
    'Next steps:',
  ];
  if (!hasCli) {
    lines.push('  1. Install the hiboss CLI:');
    lines.push('     curl -fsSL https://hiboss.org/install.sh | sh');
  }
  const stepNum = hasCli ? '1' : '2';
  if (generatedSecret) {
    lines.push(`  ${stepNum}. Create your boss account and enrol this machine:`);
    lines.push(`     export HIBOSS_BOOTSTRAP_SECRET='${generatedSecret}'`);
    lines.push(`     hiboss setup --server ${url}`);
    lines.push('     (Keep this secret private; it only works while the server has no boss/agents.)');
  } else if (secretConfigured) {
    lines.push(`  ${stepNum}. On your first machine, run:`);
    lines.push(`     hiboss setup --server ${url}`);
    lines.push('     (Use the BOOTSTRAP_SECRET already configured on this Worker.)');
  } else {
    lines.push(`  ${stepNum}. Set BOOTSTRAP_SECRET and run setup:`);
    lines.push('     cd server && npx wrangler secret put BOOTSTRAP_SECRET');
    lines.push(`     hiboss setup --server ${url}`);
  }
  return lines.join('\n');
}
