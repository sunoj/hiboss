#!/usr/bin/env node
// Generates an Ed25519 keypair for signing HiBoss Pro offline license keys.
// Private key (PKCS#8 base64) goes into Cloudflare secret LICENSE_SIGNING_PRIVATE_KEY.
// Public key (raw 32-byte base64) goes into HIBOSS_PRO_PUBLIC_KEY in iOS/macOS Info.plist.

import { writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

const destination = join(homedir(), '.hiboss-pro-signing.key');
const pair = await crypto.subtle.generateKey({ name: 'Ed25519' }, true, ['sign', 'verify']);
const pkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', pair.privateKey));
const rawPub = new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey));

const privateBase64 = Buffer.from(pkcs8).toString('base64');
const publicBase64 = Buffer.from(rawPub).toString('base64');

writeFileSync(destination, privateBase64, { mode: 0o600, flag: 'wx' });
console.log('Private key saved to ~/.hiboss-pro-signing.key');
console.log(`HIBOSS_PRO_PUBLIC_KEY=${publicBase64}`);
