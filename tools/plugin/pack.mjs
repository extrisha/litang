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

const MAX_ICON_BYTES = 64 * 1024;

function isPngBuffer(buf) {
  return (
    buf.length >= 8 &&
    buf[0] === 0x89 &&
    buf[1] === 0x50 &&
    buf[2] === 0x4e &&
    buf[3] === 0x47 &&
    buf[4] === 0x0d &&
    buf[5] === 0x0a &&
    buf[6] === 0x1a &&
    buf[7] === 0x0a
  );
}

function isWebpBuffer(buf) {
  return (
    buf.length >= 12 &&
    buf[0] === 0x52 &&
    buf[1] === 0x49 &&
    buf[2] === 0x46 &&
    buf[3] === 0x46 &&
    buf[8] === 0x57 &&
    buf[9] === 0x45 &&
    buf[10] === 0x42 &&
    buf[11] === 0x50
  );
}

function encodeIconFile(filePath) {
  const buf = fs.readFileSync(filePath);
  if (buf.length === 0 || buf.length > MAX_ICON_BYTES) {
    throw new Error(`扩展图标体积须在 1 B ~ 64 KB 之间（当前 ${buf.length} 字节）`);
  }
  const ext = path.extname(filePath).toLowerCase();
  if (ext === '.png') {
    if (!isPngBuffer(buf)) {
      throw new Error(`扩展图标文件头与 PNG 格式不符: ${filePath}`);
    }
    return `data:image/png;base64,${buf.toString('base64')}`;
  }
  if (ext === '.webp') {
    if (!isWebpBuffer(buf)) {
      throw new Error(`扩展图标文件头与 WebP 格式不符: ${filePath}`);
    }
    return `data:image/webp;base64,${buf.toString('base64')}`;
  }
  throw new Error(`扩展图标仅支持 .png 或 .webp 文件: ${filePath}`);
}

function parseArgs(argv) {
  const args = {
    manifest: '',
    out: '',
    worker: '',
    ui: '',
    theme: '',
    icon: '',
  };
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    if (token === '--manifest' && argv[i + 1]) {
      args.manifest = argv[++i];
    } else if (token === '--out' && argv[i + 1]) {
      args.out = argv[++i];
    } else if (token === '--worker' && argv[i + 1]) {
      args.worker = argv[++i];
    } else if (token === '--ui' && argv[i + 1]) {
      args.ui = argv[++i];
    } else if (token === '--theme' && argv[i + 1]) {
      args.theme = argv[++i];
    } else if (token === '--icon' && argv[i + 1]) {
      args.icon = argv[++i];
    }
  }
  return args;
}

const args = parseArgs(process.argv.slice(2));
if (!args.manifest || !args.out) {
  console.error(
    '用法: node tools/plugin/pack.mjs --manifest <manifest.json> --out <out.ltplug> [--worker worker.html] [--ui ui.html] [--theme theme.json] [--icon icon.png]',
  );
  process.exit(1);
}

const manifestPath = path.resolve(args.manifest);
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

let icon;
if (args.icon) {
  const dataUri = encodeIconFile(path.resolve(args.icon));
  if (manifest.icon && typeof manifest.icon === 'object' && manifest.icon.role) {
    icon = { dataUri, role: String(manifest.icon.role).trim() };
  } else {
    icon = dataUri;
  }
} else if (typeof manifest.icon === 'string' && manifest.icon.trim()) {
  const rawIcon = manifest.icon.trim();
  if (/\.(png|webp)$/i.test(rawIcon) && !rawIcon.startsWith('data:image/')) {
    icon = encodeIconFile(path.resolve(manifestDir, rawIcon));
  } else {
    icon = rawIcon;
  }
} else if (manifest.icon && typeof manifest.icon === 'object') {
  const obj = { ...manifest.icon };
  if (typeof obj.file === 'string' && obj.file.trim()) {
    obj.dataUri = encodeIconFile(path.resolve(manifestDir, obj.file.trim()));
    delete obj.file;
  }
  icon = obj;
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
  ...(icon !== undefined ? { icon } : {}),
  ...(uiMode ? { uiMode } : {}),
  ...(cardSlots && cardSlots.length > 0 ? { cardSlots } : {}),
  ...(themeSpec ? { theme: themeSpec } : {}),
  ...(workerHtml ? { workerHtml } : {}),
  ...(uiHtml ? { uiHtml } : {}),
};

const payload = JSON.stringify(payloadObj);
const envelopeJson = JSON.stringify({ format: 'ltplug', payload });

const bytes = Buffer.byteLength(envelopeJson, 'utf8');
if (bytes > 2 * 1024 * 1024) {
  throw new Error(`扩展包体积超出 2 MB 上限（当前 ${bytes} 字节）`);
}

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, envelopeJson, 'utf8');

const sha256 = crypto.createHash('sha256').update(envelopeJson, 'utf8').digest('hex');
console.log('已生成扩展包:', outPath);
console.log(`体积: ${bytes} bytes | SHA-256: ${sha256}`);
