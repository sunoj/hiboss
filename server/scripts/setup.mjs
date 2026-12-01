#!/usr/bin/env node
// Interactive, idempotent Cloudflare deployment wizard for a self-hosted HiBoss server.
// Automates wrangler.toml creation, D1 database provisioning, R2 bucket creation,
// web console + migrations + Worker deployment, and BOOTSTRAP_SECRET setup.
// Dependencies: Node >= 20, wrangler (installed via workspace npm ci).

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline/promises';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import {
  extractConfiguredDatabaseId,
  extractD1DatabaseIdFromCreate,
  extractWorkerUrl,
  findD1DatabaseIdFromList,
  formatNextSteps,
  hasNamedSecret,
  isAlreadyExistsError,
  patchDatabaseId,
  parseMajorNodeVersion,
} from './setup-lib.mjs';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const SERVER_DIR = path.resolve(SCRIPT_DIR, '..');
const REPO_ROOT = path.resolve(SERVER_DIR, '..');
const TOML_PATH = path.join(SERVER_DIR, 'wrangler.toml');
const EXAMPLE_PATH = path.join(SERVER_DIR, 'wrangler.toml.example');
const NPX_BIN = process.platform === 'win32' ? 'npx.cmd' : 'npx';
const NPM_BIN = process.platform === 'win32' ? 'npm.cmd' : 'npm';

function logStep(step, total, message) {
  console.log(`\n[${step}/${total}] ${message}`);
}

function runCaptured(command, args, options = {}) {
  const result = spawnSync(command, args, {
    cwd: SERVER_DIR,
    encoding: 'utf8',
    ...options,
  });
  return {
    status: result.status ?? 1,
    stdout: result.stdout || '',
    stderr: result.stderr || '',
  };
}

function runStreaming(command, args, options = {}) {
  return new Promise((resolve, reject) => {
    let combined = '';
    const child = spawn(command, args, {
      cwd: SERVER_DIR,
      stdio: ['inherit', 'pipe', 'pipe'],
      ...options,
    });
    child.stdout.on('data', (chunk) => {
      process.stdout.write(chunk);
      combined += chunk.toString('utf8');
    });
    child.stderr.on('data', (chunk) => {
      process.stderr.write(chunk);
      combined += chunk.toString('utf8');
    });
    child.on('error', reject);
    child.on('close', (code) => resolve({ status: code ?? 1, output: combined }));
  });
}

function commandExists(name) {
  const probe = process.platform === 'win32' ? 'where' : 'which';
  const result = spawnSync(probe, [name], { stdio: 'ignore' });
  return result.status === 0;
}

async function askYesNo(prompt, defaultYes = true) {
  if (!process.stdin.isTTY) return defaultYes;
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  try {
    const suffix = defaultYes ? '[Y/n]' : '[y/N]';
    const answer = (await rl.question(`${prompt} ${suffix} `)).trim().toLowerCase();
    if (!answer) return defaultYes;
    return answer === 'y' || answer === 'yes';
  } finally {
    rl.close();
  }
}

function ensurePrerequisites() {
  const major = parseMajorNodeVersion(process.version);
  if (major < 20) {
    throw new Error(`Node.js 20 or later is required (found ${process.version}).`);
  }
  if (!fs.existsSync(path.join(REPO_ROOT, 'node_modules'))) {
    throw new Error('Dependencies are not installed. Run `npm ci` in the repository root first.');
  }
}

async function ensureCloudflareLogin() {
  const check = runCaptured(NPX_BIN, ['wrangler', 'whoami']);
  if (check.status === 0 && !/not authenticated/i.test(check.stdout + check.stderr)) {
    console.log('Cloudflare account authenticated.');
    return;
  }
  console.log('Opening Cloudflare login via Wrangler...');
  const login = spawnSync(NPX_BIN, ['wrangler', 'login'], { cwd: SERVER_DIR, stdio: 'inherit' });
  if (login.status !== 0) {
    throw new Error('Cloudflare login failed. Run `cd server && npx wrangler login` and retry.');
  }
}

function ensureWranglerToml() {
  if (!fs.existsSync(TOML_PATH)) {
    fs.copyFileSync(EXAMPLE_PATH, TOML_PATH);
    console.log('Created server/wrangler.toml from wrangler.toml.example.');
  } else {
    console.log('Using existing server/wrangler.toml.');
  }
}

function ensureD1Database() {
  const toml = fs.readFileSync(TOML_PATH, 'utf8');
  const configured = extractConfiguredDatabaseId(toml);
  if (configured) {
    console.log(`D1 database already configured (${configured}).`);
    return configured;
  }
  const listed = runCaptured(NPX_BIN, ['wrangler', 'd1', 'list', '--json']);
  let databaseId = listed.status === 0 ? findD1DatabaseIdFromList(listed.stdout, 'hiboss-db') : null;
  if (databaseId) {
    console.log(`Found existing D1 database hiboss-db (${databaseId}).`);
  } else {
    console.log('Creating D1 database hiboss-db...');
    const created = runCaptured(NPX_BIN, ['wrangler', 'd1', 'create', 'hiboss-db']);
    if (created.status !== 0) {
      throw new Error(`Failed to create D1 database:\n${created.stderr || created.stdout}`);
    }
    databaseId = extractD1DatabaseIdFromCreate(created.stdout + '\n' + created.stderr);
    if (!databaseId) {
      throw new Error('Created hiboss-db, but could not parse database_id. Update server/wrangler.toml manually.');
    }
    console.log(`Created D1 database hiboss-db (${databaseId}).`);
  }
  fs.writeFileSync(TOML_PATH, patchDatabaseId(toml, databaseId), 'utf8');
  console.log('Updated database_id in server/wrangler.toml.');
  return databaseId;
}

function ensureR2Bucket() {
  const created = runCaptured(NPX_BIN, ['wrangler', 'r2', 'bucket', 'create', 'hiboss-attachments']);
  if (created.status === 0) {
    console.log('Created R2 bucket hiboss-attachments.');
    return;
  }
  const combined = created.stdout + '\n' + created.stderr;
  if (isAlreadyExistsError(combined)) {
    console.log('R2 bucket hiboss-attachments already exists.');
    return;
  }
  throw new Error(
    `Failed to create R2 bucket hiboss-attachments.\nMake sure R2 is enabled in your Cloudflare dashboard.\n${combined.trim()}`,
  );
}

async function deployServer() {
  const result = await runStreaming(NPM_BIN, ['run', 'deploy']);
  if (result.status !== 0) {
    throw new Error('Deployment failed. Fix the error above and rerun `npm run setup`.');
  }
  return extractWorkerUrl(result.output);
}

async function ensureBootstrapSecret() {
  const listed = runCaptured(NPX_BIN, ['wrangler', 'secret', 'list', '--format', 'json']);
  if (listed.status === 0 && hasNamedSecret(listed.stdout, 'BOOTSTRAP_SECRET')) {
    console.log('BOOTSTRAP_SECRET is already set on this Worker.');
    return { secretConfigured: true, generatedSecret: null };
  }
  const secret = crypto.randomBytes(32).toString('hex');
  const put = runCaptured(NPX_BIN, ['wrangler', 'secret', 'put', 'BOOTSTRAP_SECRET'], {
    input: `${secret}\n`,
  });
  if (put.status !== 0) {
    throw new Error(`Failed to set BOOTSTRAP_SECRET:\n${put.stderr || put.stdout}`);
  }
  console.log('Generated and uploaded BOOTSTRAP_SECRET to Cloudflare.');
  return { secretConfigured: true, generatedSecret: secret };
}

async function maybeLaunchCliSetup(serverUrl, generatedSecret) {
  if (!serverUrl || !generatedSecret || !process.stdin.isTTY) return false;
  if (!commandExists('hiboss')) return false;
  const launch = await askYesNo(
    `\nhiboss CLI is installed. Run \`hiboss setup --server ${serverUrl}\` now?`,
    true,
  );
  if (!launch) return false;
  console.log('\nLaunching hiboss setup (secret passed via environment, not shell history)...\n');
  const child = spawnSync('hiboss', ['setup', '--server', serverUrl], {
    stdio: 'inherit',
    env: { ...process.env, HIBOSS_BOOTSTRAP_SECRET: generatedSecret },
  });
  return child.status === 0;
}

async function main() {
  console.log('HiBoss Server Setup (Cloudflare Workers + D1 + R2)');
  const total = 6;
  logStep(1, total, 'Checking prerequisites');
  ensurePrerequisites();
  logStep(2, total, 'Checking Cloudflare authentication');
  await ensureCloudflareLogin();
  logStep(3, total, 'Preparing server/wrangler.toml and D1 database');
  ensureWranglerToml();
  ensureD1Database();
  logStep(4, total, 'Ensuring R2 attachment bucket');
  ensureR2Bucket();
  logStep(5, total, 'Building web console, running migrations, and deploying Worker');
  const serverUrl = await deployServer();
  logStep(6, total, 'Configuring BOOTSTRAP_SECRET');
  const { secretConfigured, generatedSecret } = await ensureBootstrapSecret();
  const launchedAndSucceeded = await maybeLaunchCliSetup(serverUrl, generatedSecret);
  if (!launchedAndSucceeded) {
    console.log(
      formatNextSteps({
        serverUrl,
        secretConfigured,
        generatedSecret,
        hasCli: commandExists('hiboss'),
      }),
    );
  }
}

main().catch((error) => {
  console.error(`\nSetup failed: ${error.message}`);
  process.exit(1);
});
