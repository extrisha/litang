#!/usr/bin/env node
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

const ALLOWED_PERMISSIONS = new Set([
  'net:public',
  'net:fetch',
  'auth:sso',
  'web:auth',
  'storage',
  'notify',
  'location',
  'scanner',
  'data:courses',
  'browser:open',
]);

function parseArgs(argv) {
  const args = {
    manifest: '',
    key: '',
    pqKey: '',
    out: '',
    worker: '',
    ui: '',
    theme: '',
    keyId: 'primary-2026',
  };
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    if (token === '--manifest' && argv[i + 1]) {
      args.manifest = argv[++i];
    } else if (token === '--key' && argv[i + 1]) {
      args.key = argv[++i];
    } else if (token === '--pq-key' && argv[i + 1]) {
      args.pqKey = argv[++i];
    } else if (token === '--out' && argv[i + 1]) {
      args.out = argv[++i];
    } else if (token === '--worker' && argv[i + 1]) {
      args.worker = argv[++i];
    } else if (token === '--ui' && argv[i + 1]) {
      args.ui = argv[++i];
    } else if (token === '--theme' && argv[i + 1]) {
      args.theme = argv[++i];
    } else if (token === '--key-id' && argv[i + 1]) {
      args.keyId = argv[++i];
    }
  }
  return args;
}

const args = parseArgs(process.argv.slice(2));
if (!args.manifest || !args.key || !args.out) {
  console.error(
    '用法: node tools/plugin/pack.mjs --manifest <manifest.json> --key <private.pem> [--pq-key <pq-private.pem>] --out <out.ltplug> [--worker worker.html] [--ui ui.html] [--theme theme.json] [--key-id primary-2026]',
  );
  process.exit(1);
}

const manifestPath = path.resolve(args.manifest);
const keyPath = path.resolve(args.key);
const outPath = path.resolve(args.out);

const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
const id = String(manifest.id ?? '').trim();
const name = String(manifest.name ?? '').trim();
const version = String(manifest.version ?? '').trim();

if (!/^[a-z0-9][a-z0-9._-]{2,63}$/.test(id)) {
  throw new Error(`扩展 id 格式不合法: ${id}`);
}
if (!name || !version) {
  throw new Error('manifest.json 必须包含非空的 name 与 version');
}

const permissions = Array.isArray(manifest.permissions)
  ? manifest.permissions.map((p) => String(p).trim())
  : [];
for (const perm of permissions) {
  if (!ALLOWED_PERMISSIONS.has(perm)) {
    throw new Error(`未知权限: ${perm}`);
  }
}

const hooks = Array.isArray(manifest.hooks)
  ? manifest.hooks.map((h) => String(h).trim())
  : [];

const allowedHosts = Array.isArray(manifest.allowedHosts)
  ? manifest.allowedHosts.map((h) => String(h).trim().toLowerCase()).filter(Boolean)
  : undefined;

const navSlot = manifest.navSlot && typeof manifest.navSlot === 'object'
  ? manifest.navSlot
  : undefined;

const uiModeRaw = String(manifest.uiMode ?? '').trim().toLowerCase();
const uiMode = uiModeRaw || undefined;
if (uiMode && uiMode !== 'webview' && uiMode !== 'native' && uiMode !== 'theme') {
  throw new Error(`未知 uiMode: ${uiMode}`);
}

const cardSlots = Array.isArray(manifest.cardSlots)
  ? manifest.cardSlots.map((s) => String(s).trim()).filter(Boolean)
  : undefined;

const manifestDir = path.dirname(manifestPath);
const workerPath = args.worker
  ? path.resolve(args.worker)
  : manifest.worker
    ? path.resolve(manifestDir, String(manifest.worker))
    : '';
const uiPath = args.ui
  ? path.resolve(args.ui)
  : manifest.ui
    ? path.resolve(manifestDir, String(manifest.ui))
    : '';

let themeSpec;
if (args.theme) {
  themeSpec = JSON.parse(fs.readFileSync(path.resolve(args.theme), 'utf8'));
} else if (typeof manifest.theme === 'string' && manifest.theme.trim()) {
  themeSpec = JSON.parse(
    fs.readFileSync(path.resolve(manifestDir, manifest.theme.trim()), 'utf8'),
  );
} else if (manifest.theme && typeof manifest.theme === 'object') {
  themeSpec = manifest.theme;
}

const workerHtml = workerPath ? fs.readFileSync(workerPath, 'utf8') : undefined;
const uiHtml = uiPath ? fs.readFileSync(uiPath, 'utf8') : undefined;

if (uiMode === 'theme') {
  if (!themeSpec || typeof themeSpec !== 'object') {
    throw new Error('uiMode 为 theme 时必须提供 theme.json 或 manifest.theme');
  }
  if (workerHtml || uiHtml) {
    throw new Error('theme 模式扩展不得包含 workerHtml 或 uiHtml');
  }
  if (permissions.length > 0 || hooks.length > 0 || (allowedHosts && allowedHosts.length > 0)) {
    throw new Error('theme 模式扩展不支持声明 permissions、hooks 或 allowedHosts');
  }
  if (navSlot || (cardSlots && cardSlots.length > 0)) {
    throw new Error('theme 模式扩展不支持声明 navSlot 或 cardSlots');
  }
} else {
  if (themeSpec) {
    throw new Error('声明 theme 配置的扩展必须将 uiMode 设为 theme');
  }
  if (uiMode === 'native' && (!workerHtml || !workerHtml.trim())) {
    throw new Error('uiMode 为 native 时必须提供 workerHtml');
  }
  if ((!workerHtml || !workerHtml.trim()) && (!uiHtml || !uiHtml.trim())) {
    throw new Error('至少需要提供 workerHtml 或 uiHtml');
  }
}

const payloadObj = {
  schemaVersion: 1,
  id,
  name,
  version,
  minHostApi: Number(manifest.minHostApi ?? (uiMode === 'theme' ? 5 : 1)),
  description: String(manifest.description ?? ''),
  permissions,
  hooks,
  ...(allowedHosts && allowedHosts.length > 0 ? { allowedHosts } : {}),
  ...(navSlot ? { navSlot } : {}),
  ...(uiMode ? { uiMode } : {}),
  ...(cardSlots && cardSlots.length > 0 ? { cardSlots } : {}),
  ...(themeSpec ? { theme: themeSpec } : {}),
  ...(workerHtml ? { workerHtml } : {}),
  ...(uiHtml ? { uiHtml } : {}),
};

const payload = JSON.stringify(payloadObj);
const payloadBuf = Buffer.from(payload, 'utf8');
const privateKeyPem = fs.readFileSync(keyPath, 'utf8');
const privateKey = crypto.createPrivateKey(privateKeyPem);
const signatureBuf = crypto.sign('RSA-SHA256', payloadBuf, privateKey);

const publicKey = crypto.createPublicKey(privateKey);
const verified = crypto.verify(
  'RSA-SHA256',
  payloadBuf,
  publicKey,
  signatureBuf,
);
if (!verified) {
  throw new Error('RSA 签名自检失败');
}

const envelopeObj = {
  format: 'ltplug',
  keyId: args.keyId,
  payload,
  signature: signatureBuf.toString('base64'),
};

if (args.pqKey) {
  const pqKeyPath = path.resolve(args.pqKey);
  const pqPrivatePem = fs.readFileSync(pqKeyPath, 'utf8');
  const pqPrivateKey = crypto.createPrivateKey(pqPrivatePem);
  const pqSigBuf = crypto.sign(null, payloadBuf, pqPrivateKey);
  const pqPublicKey = crypto.createPublicKey(pqPrivateKey);
  const pqVerified = crypto.verify(null, payloadBuf, pqPublicKey, pqSigBuf);
  if (!pqVerified) {
    throw new Error('ML-DSA-65 签名自检失败');
  }
  envelopeObj.pqAlg = 'ml-dsa-65';
  envelopeObj.pqSignature = pqSigBuf.toString('base64');
}

const envelopeJson = JSON.stringify(envelopeObj);

const bytes = Buffer.byteLength(envelopeJson, 'utf8');
if (bytes > 2 * 1024 * 1024) {
  throw new Error(`扩展包体积超出 2 MB 上限（当前 ${bytes} 字节）`);
}

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, envelopeJson, 'utf8');

const sha256 = crypto.createHash('sha256').update(envelopeJson, 'utf8').digest('hex');
const sigMode = envelopeObj.pqAlg ? 'RSA-3072 + ML-DSA-65 混合抗量子签名' : '仅 RSA-3072';
console.log(`已生成签名扩展包 (${sigMode}): ${outPath}`);
console.log(`体积: ${bytes} bytes | SHA-256: ${sha256}`);
