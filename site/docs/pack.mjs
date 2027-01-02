#!/usr/bin/env node
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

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
  'data:schedule',
  'data:courseHistory',
  'browser:open',
]);

const SCHEMA_VERSION = 2;
const MIN_HOST_API = 8;
const MIN_ARCHIVE_HOST_API = 9;
const MAX_HOST_API = 10;

const MAX_JSON_PACKAGE_BYTES = 2 * 1024 * 1024;
const MAX_ARCHIVE_BYTES = 64 * 1024 * 1024;
const MAX_ARCHIVE_UNPACKED_BYTES = 128 * 1024 * 1024;
const MAX_ARCHIVE_FILES = 4000;
const MAX_TEXT_ENTRY_BYTES = 4 * 1024 * 1024;
const MAX_ICON_BYTES = 64 * 1024;

const WINDOWS_RESERVED_NAMES = new Set([
  'con', 'prn', 'aux', 'nul',
  'com1', 'com2', 'com3', 'com4', 'com5', 'com6', 'com7', 'com8', 'com9',
  'lpt1', 'lpt2', 'lpt3', 'lpt4', 'lpt5', 'lpt6', 'lpt7', 'lpt8', 'lpt9',
]);

const HOST_PATTERN = /^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$/;
const IPV4_PATTERN = /^\d{1,3}(?:\.\d{1,3}){3}$/;
const VALID_TLD_PATTERN = /\.[a-z]{2,}$/;

function isValidAllowedHostEntry(raw) {
  const host = String(raw ?? '').trim().toLowerCase();
  if (!host || host === 'localhost' || IPV4_PATTERN.test(host) || !VALID_TLD_PATTERN.test(host)) {
    return false;
  }
  if (host.startsWith('*.')) {
    const suffix = host.slice(2);
    if (!suffix || suffix.includes('*') || suffix === 'localhost' ||
        IPV4_PATTERN.test(suffix) || !VALID_TLD_PATTERN.test(suffix) || !HOST_PATTERN.test(suffix)) {
      return false;
    }
    return suffix.split('.').length >= 3;
  }
  return HOST_PATTERN.test(host);
}

const STORE_EXTENSIONS = new Set([
  '.png', '.webp', '.jpg', '.jpeg', '.gif', '.avif',
  '.woff', '.woff2', '.mp3', '.m4a', '.ogg', '.mp4', '.webm',
  '.zip', '.gz', '.br',
]);

const IGNORED_NAMES = new Set([
  '.git', '.svn', '.hg', 'node_modules', '.DS_Store', 'Thumbs.db', 'README.md',
]);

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

const crc32 = typeof zlib.crc32 === 'function'
  ? (buf) => zlib.crc32(buf) >>> 0
  : (() => {
      const table = new Uint32Array(256);
      for (let i = 0; i < 256; i++) {
        let c = i;
        for (let k = 0; k < 8; k++) {
          c = (c & 1) !== 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
        }
        table[i] = c >>> 0;
      }
      return (buf) => {
        let c = 0xffffffff;
        for (let i = 0; i < buf.length; i++) {
          c = table[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
        }
        return (c ^ 0xffffffff) >>> 0;
      };
    })();

function writeZipToFile(outPath, entries) {
  let fd = fs.openSync(outPath, 'w');
  const centralParts = [];
  let offset = 0;
  let unpackedTotal = 0;

  try {
    for (const { name, absPath, data: inlineData } of entries) {
      const data = inlineData ?? fs.readFileSync(absPath);
      unpackedTotal += data.length;
      if (unpackedTotal > MAX_ARCHIVE_UNPACKED_BYTES) {
        throw new Error(`扩展归档包解压总体积超出 128 MB 上限（当前 ${unpackedTotal} 字节）`);
      }

      const nameBuf = Buffer.from(name, 'utf8');
      const crc = crc32(data);
      const ext = path.extname(name).toLowerCase();

      let method = 0;
      let payload = data;
      if (!STORE_EXTENSIONS.has(ext) && data.length > 64) {
        const deflated = zlib.deflateRawSync(data, { level: 6 });
        if (deflated.length < data.length) {
          method = 8;
          payload = deflated;
        }
      }

      const localHeader = Buffer.alloc(30);
      localHeader.writeUInt32LE(0x04034b50, 0);
      localHeader.writeUInt16LE(20, 4); // version needed 2.0
      localHeader.writeUInt16LE(0x0800, 6); // UTF-8 filename flag
      localHeader.writeUInt16LE(method, 8);
      localHeader.writeUInt16LE(0, 10); // mod time
      localHeader.writeUInt16LE(0x21, 12); // mod date (1980-01-01)
      localHeader.writeUInt32LE(crc, 14);
      localHeader.writeUInt32LE(payload.length, 18);
      localHeader.writeUInt32LE(data.length, 22);
      localHeader.writeUInt16LE(nameBuf.length, 26);
      localHeader.writeUInt16LE(0, 28); // extra length

      const nextOffset = offset + localHeader.length + nameBuf.length + payload.length;
      if (nextOffset > MAX_ARCHIVE_BYTES) {
        throw new Error(`扩展归档包体积超出 64 MB 上限（已达 ${nextOffset} 字节）`);
      }

      fs.writeSync(fd, localHeader);
      fs.writeSync(fd, nameBuf);
      if (payload.length > 0) {
        fs.writeSync(fd, payload);
      }

      const centralHeader = Buffer.alloc(46);
      centralHeader.writeUInt32LE(0x02014b50, 0);
      centralHeader.writeUInt16LE((3 << 8) | 20, 4); // Unix + 2.0
      centralHeader.writeUInt16LE(20, 6); // version needed
      centralHeader.writeUInt16LE(0x0800, 8); // UTF-8 flag
      centralHeader.writeUInt16LE(method, 10);
      centralHeader.writeUInt16LE(0, 12);
      centralHeader.writeUInt16LE(0x21, 14);
      centralHeader.writeUInt32LE(crc, 16);
      centralHeader.writeUInt32LE(payload.length, 20);
      centralHeader.writeUInt32LE(data.length, 24);
      centralHeader.writeUInt16LE(nameBuf.length, 28);
      centralHeader.writeUInt16LE(0, 30); // extra length
      centralHeader.writeUInt16LE(0, 32); // comment length
      centralHeader.writeUInt16LE(0, 34); // disk number
      centralHeader.writeUInt16LE(0, 36); // internal attrs
      centralHeader.writeUInt32LE((0o100644 << 16) >>> 0, 38); // regular file 0644
      centralHeader.writeUInt32LE(offset >>> 0, 42);

      centralParts.push(centralHeader, nameBuf);
      offset = nextOffset;
    }

    const centralBuf = Buffer.concat(centralParts);
    const eocd = Buffer.alloc(22);
    eocd.writeUInt32LE(0x06054b50, 0);
    eocd.writeUInt16LE(0, 4); // disk number
    eocd.writeUInt16LE(0, 6); // central dir disk
    eocd.writeUInt16LE(entries.length, 8);
    eocd.writeUInt16LE(entries.length, 10);
    eocd.writeUInt32LE(centralBuf.length, 12);
    eocd.writeUInt32LE(offset >>> 0, 16);
    eocd.writeUInt16LE(0, 20); // comment length

    const totalZipBytes = offset + centralBuf.length + eocd.length;
    if (totalZipBytes > MAX_ARCHIVE_BYTES) {
      throw new Error(`扩展归档包体积超出 64 MB 上限（当前 ${totalZipBytes} 字节）`);
    }
    fs.writeSync(fd, centralBuf);
    fs.writeSync(fd, eocd);
    return { unpackedTotal, zipBytes: totalZipBytes };
  } catch (err) {
    if (fd !== null) {
      try { fs.closeSync(fd); } catch {}
      fd = null;
    }
    try { fs.unlinkSync(outPath); } catch {}
    throw err;
  } finally {
    if (fd !== null) {
      try { fs.closeSync(fd); } catch {}
      fd = null;
    }
  }
}

function hashFileSha256(filePath) {
  const hash = crypto.createHash('sha256');
  const fd = fs.openSync(filePath, 'r');
  const chunk = Buffer.allocUnsafe(256 * 1024);
  try {
    while (true) {
      const n = fs.readSync(fd, chunk, 0, chunk.length, null);
      if (n <= 0) break;
      hash.update(n === chunk.length ? chunk : chunk.subarray(0, n));
    }
  } finally {
    fs.closeSync(fd);
  }
  return hash.digest('hex');
}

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

function validateIconBuffer(buf, filePath) {
  if (buf.length === 0 || buf.length > MAX_ICON_BYTES) {
    throw new Error(`扩展图标体积须在 1 B ~ 64 KB 之间（当前 ${buf.length} 字节）`);
  }
  const ext = path.extname(filePath).toLowerCase();
  if (ext === '.png') {
    if (!isPngBuffer(buf)) {
      throw new Error(`扩展图标文件头与 PNG 格式不符: ${filePath}`);
    }
    return 'image/png';
  }
  if (ext === '.webp') {
    if (!isWebpBuffer(buf)) {
      throw new Error(`扩展图标文件头与 WebP 格式不符: ${filePath}`);
    }
    return 'image/webp';
  }
  throw new Error(`扩展图标仅支持 .png 或 .webp 文件: ${filePath}`);
}

function encodeIconFile(filePath) {
  const buf = fs.readFileSync(filePath);
  const mime = validateIconBuffer(buf, filePath);
  return `data:${mime};base64,${buf.toString('base64')}`;
}

function isInsideRootRel(relFromRoot) {
  return Boolean(
    relFromRoot &&
    relFromRoot !== '..' &&
    !relFromRoot.startsWith(`..${path.sep}`) &&
    !relFromRoot.startsWith('../') &&
    !path.isAbsolute(relFromRoot),
  );
}

function normalizeRelPath(raw) {
  let v = String(raw ?? '').trim().replaceAll('\\', '/');
  while (v.startsWith('./')) v = v.slice(2);
  if (!v || v.startsWith('/') || /^[a-zA-Z]:/.test(v) || /[\x00-\x1f\x7f]/.test(v)) {
    throw new Error(`非法的包内相对路径: ${raw}`);
  }
  const segs = v.split('/');
  for (const s of segs) {
    if (!s || s === '.' || s === '..' || s.startsWith('.litang_') ||
        s.endsWith('.') || s.endsWith(' ') || /[<>:"|?*]/.test(s)) {
      throw new Error(`非法的包内相对路径: ${raw}`);
    }
    const dot = s.indexOf('.');
    const stem = (dot >= 0 ? s.slice(0, dot) : s).toLowerCase();
    if (WINDOWS_RESERVED_NAMES.has(stem)) {
      throw new Error(`包内路径包含 Windows 保留设备名: ${raw}`);
    }
  }
  return segs.join('/');
}

function parseArgs(argv) {
  const args = {
    manifest: '',
    out: '',
    worker: '',
    ui: '',
    theme: '',
    icon: '',
    format: 'auto',
    root: '',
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
    } else if (token === '--format' && argv[i + 1]) {
      args.format = String(argv[++i]).trim().toLowerCase();
    } else if (token === '--root' && argv[i + 1]) {
      args.root = argv[++i];
    }
  }
  return args;
}

function collectDirectoryFiles(rootDir, excludedAbsPaths) {
  const result = new Map();
  const seenLower = new Set();

  function walk(dir, prefix) {
    const items = fs.readdirSync(dir);
    for (const name of items) {
      if (IGNORED_NAMES.has(name) || name.startsWith('.litang_')) continue;
      if (name.toLowerCase().endsWith('.ltplug')) continue;
      const abs = path.join(dir, name);
      if (excludedAbsPaths.has(path.resolve(abs))) continue;
      const stat = fs.lstatSync(abs);
      if (stat.isSymbolicLink()) {
        throw new Error(`扩展包目录不允许包含符号链接: ${abs}`);
      }
      const rel = prefix ? `${prefix}/${name}` : name;
      if (stat.isDirectory()) {
        walk(abs, rel);
      } else if (stat.isFile()) {
        const normalized = normalizeRelPath(rel);
        const lower = normalized.toLowerCase();
        if (seenLower.has(lower)) {
          throw new Error(`扩展包目录存在大小写冲突的文件路径: ${normalized}`);
        }
        seenLower.add(lower);
        result.set(normalized, { absPath: abs });
      }
    }
  }

  walk(rootDir, '');
  return result;
}

const args = parseArgs(process.argv.slice(2));
if (!args.manifest || !args.out) {
  console.error(
    '用法: node tools/plugin/pack.mjs --manifest <manifest.json> --out <out.ltplug> ' +
      '[--format auto|json|zip] [--root <dir>] [--worker worker.html] [--ui ui.html] [--theme theme.json] [--icon icon.png]',
  );
  process.exit(1);
}
if (!['auto', 'json', 'zip'].includes(args.format)) {
  throw new Error(`不支持的 --format 值: ${args.format}（仅支持 auto | json | zip）`);
}

const manifestPath = path.resolve(args.manifest);
const outPath = path.resolve(args.out);
const manifestDir = path.dirname(manifestPath);
const rootDir = args.root ? path.resolve(args.root) : manifestDir;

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

const allowedHosts = Array.isArray(manifest.allowedHosts)
  ? manifest.allowedHosts.map((h) => String(h).trim().toLowerCase()).filter(Boolean)
  : undefined;
if (allowedHosts) {
  for (const host of allowedHosts) {
    if (!isValidAllowedHostEntry(host)) {
      throw new Error(`allowedHosts 包含非法域名: ${host}`);
    }
  }
}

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
let themeFilePath = '';
if (args.theme) {
  themeFilePath = path.resolve(args.theme);
  themeSpec = JSON.parse(fs.readFileSync(themeFilePath, 'utf8'));
} else if (typeof manifest.theme === 'string' && manifest.theme.trim()) {
  themeFilePath = path.resolve(manifestDir, manifest.theme.trim());
  themeSpec = JSON.parse(fs.readFileSync(themeFilePath, 'utf8'));
} else if (manifest.theme && typeof manifest.theme === 'object') {
  themeSpec = manifest.theme;
}

let iconFilePath = '';
let iconForJson;
let iconForZip;
if (args.icon) {
  iconFilePath = path.resolve(args.icon);
  const dataUri = encodeIconFile(iconFilePath);
  const relFromRoot = path.relative(rootDir, iconFilePath);
  const relOrName = isInsideRootRel(relFromRoot)
    ? normalizeRelPath(relFromRoot)
    : path.basename(iconFilePath);
  if (manifest.icon && typeof manifest.icon === 'object' && manifest.icon.role) {
    const role = String(manifest.icon.role).trim();
    if (!ALLOWED_THEME_ROLES.has(role)) {
      throw new Error(`不支持的扩展图标语义色角色: ${role}`);
    }
    iconForJson = { dataUri, role };
    iconForZip = { file: relOrName, role };
  } else {
    iconForJson = dataUri;
    iconForZip = relOrName;
  }
} else if (typeof manifest.icon === 'string' && manifest.icon.trim()) {
  const rawIcon = manifest.icon.trim();
  if (/\.(png|webp)$/i.test(rawIcon) && !rawIcon.startsWith('data:image/')) {
    iconFilePath = path.resolve(manifestDir, rawIcon);
    iconForJson = encodeIconFile(iconFilePath);
    iconForZip = normalizeRelPath(rawIcon);
  } else if (rawIcon.startsWith('data:image/')) {
    iconForJson = rawIcon;
    iconForZip = rawIcon;
  } else if (ALLOWED_ICONS.has(rawIcon)) {
    iconForJson = rawIcon;
    iconForZip = rawIcon;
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
    iconFilePath = path.resolve(manifestDir, obj.file.trim());
    const dataUri = encodeIconFile(iconFilePath);
    iconForJson = { ...obj, dataUri };
    delete iconForJson.file;
    iconForZip = { ...obj, file: normalizeRelPath(obj.file.trim()) };
  } else {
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
    iconForJson = obj;
    iconForZip = obj;
  }
}

function readTextEntry(filePath, label) {
  const buf = fs.readFileSync(filePath);
  if (buf.length > MAX_TEXT_ENTRY_BYTES) {
    throw new Error(`扩展${label}体积超出 4 MB 上限: ${filePath}`);
  }
  return buf.toString('utf8');
}

const workerHtml = workerPath ? readTextEntry(workerPath, '后台入口文件') : undefined;
const uiHtml = uiPath ? readTextEntry(uiPath, '界面入口文件') : undefined;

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

const knownSingleFileAbs = new Set(
  [manifestPath, workerPath, uiPath, themeFilePath, iconFilePath, outPath]
    .filter(Boolean)
    .map((p) => path.resolve(p)),
);

const dirFiles = collectDirectoryFiles(rootDir, new Set([outPath]));
const hasExtraAssets = [...dirFiles.keys()].some((rel) => {
  const abs = path.resolve(rootDir, rel);
  return !knownSingleFileAbs.has(abs);
});

const rawMinHostApi = manifest.minHostApi;
if (
  rawMinHostApi !== undefined &&
  (typeof rawMinHostApi !== 'number' || !Number.isInteger(rawMinHostApi))
) {
  throw new Error(`minHostApi 必须为整数（当前 ${rawMinHostApi}）`);
}
if (
  rawMinHostApi !== undefined &&
  (rawMinHostApi < MIN_HOST_API || rawMinHostApi > MAX_HOST_API)
) {
  throw new Error(
    `schemaVersion ${SCHEMA_VERSION} 要求 minHostApi 位于 ${MIN_HOST_API}..${MAX_HOST_API}（当前 ${rawMinHostApi}）`,
  );
}

function buildJsonEnvelope() {
  const minHostApi = rawMinHostApi ?? MIN_HOST_API;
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
    ...(iconForJson !== undefined ? { icon: iconForJson } : {}),
    ...(uiMode ? { uiMode } : {}),
    ...(cardSlots && cardSlots.length > 0 ? { cardSlots } : {}),
    ...(themeSpec ? { theme: themeSpec } : {}),
    ...(workerHtml ? { workerHtml } : {}),
    ...(uiHtml ? { uiHtml } : {}),
  };
  const payload = JSON.stringify(payloadObj);
  return JSON.stringify({ format: 'ltplug', payload });
}

let useZip = args.format === 'zip' || (args.format === 'auto' && hasExtraAssets);
let jsonEnvelope = '';
if (!useZip) {
  jsonEnvelope = buildJsonEnvelope();
  const jsonBytes = Buffer.byteLength(jsonEnvelope, 'utf8');
  if (jsonBytes > MAX_JSON_PACKAGE_BYTES) {
    if (args.format === 'json') {
      throw new Error(`JSON 扩展包体积超出 2 MB 上限（当前 ${jsonBytes} 字节），请改用 --format zip`);
    }
    useZip = true;
  }
}

fs.mkdirSync(path.dirname(outPath), { recursive: true });

if (!useZip) {
  const bytes = Buffer.byteLength(jsonEnvelope, 'utf8');
  fs.writeFileSync(outPath, jsonEnvelope, 'utf8');
  const sha256 = crypto.createHash('sha256').update(jsonEnvelope, 'utf8').digest('hex');
  console.log('已生成扩展包 (JSON):', outPath);
  console.log(`体积: ${bytes} bytes | SHA-256: ${sha256}`);
  process.exit(0);
}

// 多文件 ZIP 归档打包
let zipMinHostApi = rawMinHostApi ?? MIN_ARCHIVE_HOST_API;
if (zipMinHostApi < MIN_ARCHIVE_HOST_API) {
  console.log(
    `提示: ZIP 多文件归档要求 Host API v${MIN_ARCHIVE_HOST_API}，已将输出 manifest.minHostApi 从 ${zipMinHostApi} 调整为 ${MIN_ARCHIVE_HOST_API}`,
  );
  zipMinHostApi = MIN_ARCHIVE_HOST_API;
}

const zipFiles = new Map(dirFiles);

function registerEntryFile(absPath, defaultRel) {
  if (!absPath) return undefined;
  const relFromRoot = path.relative(rootDir, absPath);
  const rel = isInsideRootRel(relFromRoot)
    ? normalizeRelPath(relFromRoot)
    : normalizeRelPath(defaultRel);
  zipFiles.set(rel, { absPath });
  return rel;
}

const workerEntry = registerEntryFile(workerPath, 'worker.html');
const uiEntry = registerEntryFile(uiPath, 'ui.html');
const themeEntry = themeFilePath ? registerEntryFile(themeFilePath, 'theme.json') : undefined;
if (iconFilePath) {
  const targetIconRel = typeof iconForZip === 'string' ? iconForZip : iconForZip?.file;
  if (targetIconRel) {
    registerEntryFile(iconFilePath, targetIconRel);
  }
}

const zipManifest = {
  schemaVersion: SCHEMA_VERSION,
  id,
  name,
  version,
  minHostApi: zipMinHostApi,
  description: String(manifest.description ?? ''),
  permissions,
  ...(allowedHosts && allowedHosts.length > 0 ? { allowedHosts } : {}),
  ...(navSlot ? { navSlot } : {}),
  ...(iconForZip !== undefined ? { icon: iconForZip } : {}),
  ...(uiMode ? { uiMode } : {}),
  ...(cardSlots && cardSlots.length > 0 ? { cardSlots } : {}),
  ...(themeEntry ? { theme: themeEntry } : themeSpec ? { theme: themeSpec } : {}),
  ...(workerEntry ? { worker: workerEntry } : {}),
  ...(uiEntry ? { ui: uiEntry } : {}),
};

zipFiles.set('manifest.json', {
  data: Buffer.from(`${JSON.stringify(zipManifest, null, 2)}\n`, 'utf8'),
});

if (zipFiles.size > MAX_ARCHIVE_FILES) {
  throw new Error(`扩展归档包文件数超出 ${MAX_ARCHIVE_FILES} 上限（当前 ${zipFiles.size}）`);
}

const sortedEntries = [...zipFiles.entries()]
  .sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0))
  .map(([entryName, ref]) => ({ name: entryName, ...ref }));

const { unpackedTotal, zipBytes } = writeZipToFile(outPath, sortedEntries);
const sha256 = hashFileSha256(outPath);
console.log('已生成扩展包 (ZIP):', outPath);
console.log(
  `文件数: ${sortedEntries.length} | 解压体积: ${unpackedTotal} bytes | 压缩体积: ${zipBytes} bytes | SHA-256: ${sha256}`,
);
