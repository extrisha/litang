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
  'data:profile',
  'data:calendar',
  'data:places',
  'data:notices',
  'data:courses',
  'data:courseHistory',
  'browser:open',
]);

const SCHEMA_VERSION = 2;
const MIN_HOST_API = 8;
const DEFAULT_HOST_API = 8;

const ALLOWED_CARD_SLOTS = new Set([
  'home.top',
  'life.top',
  'life.bottom',
  'profile.cards',
]);

const ALLOWED_NAV_SLOTS = new Set([
  'nav.slot3',
  'nav.reselect.home',
  'nav.reselect.life',
  'nav.reselect.today',
  'nav.reselect.profile',
]);

const ALLOWED_THEME_ROLES = new Set([
  'navNotice',
  'navLife',
  'navToday',
  'navMap',
  'navProfile',
  'space',
  'classroom',
  'rollcall',
  'exam',
  'todo',
  'course',
  'dorm',
  'grades',
  'academic',
  'rank',
  'sport',
  'xuegong',
  'jwgl',
  'scheduleToday',
]);

const ALLOWED_ICONS = new Set([
  'home', 'dashboard', 'apps', 'widgets', 'layers', 'explore', 'list',
  'grid_view', 'menu', 'more_horiz', 'arrow_forward', 'open_in_new', 'extension',
  'add', 'edit', 'delete', 'search', 'filter', 'sort', 'refresh', 'sync',
  'check', 'close', 'copy', 'share', 'download', 'upload', 'send', 'play',
  'pause', 'restart', 'tune', 'settings',
  'calendar', 'event', 'today', 'schedule', 'timer', 'alarm', 'history',
  'school', 'book', 'article', 'local_library', 'assignment', 'calculate',
  'science', 'translate', 'rate_review',
  'restaurant', 'coffee', 'storefront', 'shopping_bag', 'wallet', 'credit_card',
  'receipt', 'event_seat', 'building', 'wifi', 'bolt',
  'forum', 'chat', 'mail', 'phone', 'notifications', 'person', 'group',
  'bookmark', 'bookmark_outline', 'star', 'star_outline', 'favorite',
  'favorite_border', 'thumb_up',
  'description', 'folder', 'link', 'tag', 'label', 'code', 'terminal',
  'palette', 'brush', 'sparkles', 'qr_code', 'photo', 'videocam', 'music_note',
  'cloud', 'wb_sunny',
  'map', 'location', 'pin', 'radar', 'directions_bus', 'directions_walk',
  'info', 'warning', 'help', 'feedback', 'bug_report', 'visibility', 'lock',
  'key', 'shield', 'logout', 'trending_up', 'analytics',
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

const rawMinHostApi = manifest.minHostApi === undefined
  ? DEFAULT_HOST_API
  : manifest.minHostApi;
if (typeof rawMinHostApi !== 'number' || !Number.isInteger(rawMinHostApi)) {
  throw new Error(`minHostApi 必须为整数（当前 ${manifest.minHostApi}）`);
}
if (rawMinHostApi < MIN_HOST_API || rawMinHostApi > DEFAULT_HOST_API) {
  throw new Error(
    `schemaVersion ${SCHEMA_VERSION} 要求 minHostApi 位于 ${MIN_HOST_API}..${DEFAULT_HOST_API}（当前 ${rawMinHostApi}）`,
  );
}
const minHostApi = rawMinHostApi;

const allowedHosts = Array.isArray(manifest.allowedHosts)
  ? manifest.allowedHosts.map((h) => String(h).trim().toLowerCase()).filter(Boolean)
  : undefined;

const navSlot = manifest.navSlot && typeof manifest.navSlot === 'object'
  ? manifest.navSlot
  : undefined;
if (manifest.navSlot !== undefined && manifest.navSlot !== null && !navSlot) {
  throw new Error('navSlot 必须为对象');
}
if (navSlot) {
  const slot = String(navSlot.slot ?? '').trim();
  if (!ALLOWED_NAV_SLOTS.has(slot)) {
    throw new Error(`不支持的导航槽位: ${slot}`);
  }
  const label = String(navSlot.label ?? '').trim();
  const labelLen = [...label].length;
  if (labelLen < 1 || labelLen > 8) {
    throw new Error('导航槽位名称须为 1~8 个字符');
  }
  const navIcon = String(navSlot.icon ?? 'extension').trim();
  if (!ALLOWED_ICONS.has(navIcon)) {
    throw new Error(`不支持的导航槽位图标: ${navIcon}`);
  }
}

const uiModeRaw = String(manifest.uiMode ?? '').trim().toLowerCase();
const uiMode = uiModeRaw || undefined;
if (uiMode && uiMode !== 'webview' && uiMode !== 'native' && uiMode !== 'theme') {
  throw new Error(`未知 uiMode: ${uiMode}`);
}

const cardSlots = Array.isArray(manifest.cardSlots)
  ? manifest.cardSlots.map((s) => String(s).trim()).filter(Boolean)
  : undefined;
if (manifest.cardSlots !== undefined && manifest.cardSlots !== null && !Array.isArray(manifest.cardSlots)) {
  throw new Error('cardSlots 必须为数组');
}
if (cardSlots) {
  for (const slot of cardSlots) {
    if (!ALLOWED_CARD_SLOTS.has(slot)) {
      throw new Error(`不支持的卡片槽位: ${slot}`);
    }
  }
}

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
    const role = String(manifest.icon.role).trim();
    if (!ALLOWED_THEME_ROLES.has(role)) {
      throw new Error(`不支持的扩展图标语义色角色: ${role}`);
    }
    icon = { dataUri, role };
  } else {
    icon = dataUri;
  }
} else if (typeof manifest.icon === 'string' && manifest.icon.trim()) {
  const rawIcon = manifest.icon.trim();
  if (/\.(png|webp)$/i.test(rawIcon) && !rawIcon.startsWith('data:image/')) {
    icon = encodeIconFile(path.resolve(manifestDir, rawIcon));
  } else if (rawIcon.startsWith('data:image/')) {
    icon = rawIcon;
  } else if (ALLOWED_ICONS.has(rawIcon)) {
    icon = rawIcon;
  } else {
    throw new Error(`不支持的扩展图标名称或格式: ${rawIcon}`);
  }
} else if (manifest.icon && typeof manifest.icon === 'object') {
  const obj = { ...manifest.icon };
  if (obj.role !== undefined && obj.role !== null) {
    const role = String(obj.role).trim();
    if (role && !ALLOWED_THEME_ROLES.has(role)) {
      throw new Error(`不支持的扩展图标语义色角色: ${role}`);
    }
  }
  if (typeof obj.file === 'string' && obj.file.trim()) {
    obj.dataUri = encodeIconFile(path.resolve(manifestDir, obj.file.trim()));
    delete obj.file;
  }
  if (obj.name !== undefined && obj.name !== null) {
    const symbolName = String(obj.name).trim();
    if (!ALLOWED_ICONS.has(symbolName)) {
      throw new Error(`不支持的扩展图标名称: ${symbolName}`);
    }
    obj.name = symbolName;
  }
  const provided =
    (obj.dataUri !== undefined || obj.image !== undefined ? 1 : 0) +
    (obj.emoji !== undefined ? 1 : 0) +
    (obj.name !== undefined ? 1 : 0);
  if (provided !== 1) {
    throw new Error('扩展图标对象须在 dataUri/image/file、emoji、name 中恰好指定一项');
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
  if (permissions.length > 0 || (allowedHosts && allowedHosts.length > 0)) {
    throw new Error('theme 模式扩展不支持声明 permissions 或 allowedHosts');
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
  if (cardSlots && cardSlots.length > 0 && uiMode !== 'native') {
    throw new Error('声明嵌入式卡片槽的扩展必须启用 native 界面模式');
  }
  if ((!workerHtml || !workerHtml.trim()) && (!uiHtml || !uiHtml.trim())) {
    throw new Error('至少需要提供 workerHtml 或 uiHtml');
  }
  if (
    navSlot &&
    !(uiMode === 'native'
      ? Boolean(workerHtml && workerHtml.trim())
      : Boolean(uiHtml && uiHtml.trim()))
  ) {
    throw new Error('声明导航槽位的扩展必须包含 uiHtml 或启用 native 模式');
  }
}

const payloadObj = {
  schemaVersion: SCHEMA_VERSION,
  id,
  name,
  version,
  minHostApi,
  description: String(manifest.description ?? ''),
  permissions,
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
