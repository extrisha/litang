#!/usr/bin/env node
// 发版助手：把打出来的 APK / Windows 安装器与便携包写进 update.json
//
// 用法（Android 保持兼容）：
//   node tools/release/set-update.mjs --apk path/to/app-release.apk \
//        --version 0.8.7 --code 101 [--mandatory] [--notes "更新说明"]
//
// 用法（同步/单独写入 Windows）：
//   node tools/release/set-update.mjs --win-setup dist/litang-windows-x64-setup.exe \
//        --win-portable dist/litang-windows-x64-portable.zip \
//        --win-version 0.8.7 --win-code 101 [--win-mandatory] [--notes "…"]

import { createHash } from 'node:crypto';
import { readFile, stat, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = join(__dirname, '..', '..');
const MANIFEST = join(ROOT, 'update.json');

const args = process.argv.slice(2);
const flag = (name) => args.includes(`--${name}`);
const value = (name) => {
  const prefix = `--${name}=`;
  const eq = args.find((a) => a.startsWith(prefix));
  if (eq) {
    const v = eq.slice(prefix.length);
    return v.length > 0 ? v : null;
  }
  const i = args.indexOf(`--${name}`);
  if (i >= 0 && i + 1 < args.length && !args[i + 1].startsWith('--')) {
    return args[i + 1];
  }
  return null;
};

async function sha256File(filePath, label) {
  const info = await stat(filePath).catch(() => null);
  if (!info || !info.isFile()) {
    console.error(`找不到 ${label}: ${filePath}`);
    process.exit(2);
  }
  const digest = createHash('sha256')
    .update(await readFile(filePath))
    .digest('hex');
  return { digest, size: info.size };
}

const apkPath = value('apk');
const version = value('version')?.trim().replace(/^v/i, '') ?? null;
const code = Number(value('code'));
const notes = value('notes');
const mandatory = flag('mandatory');
const dry = flag('dry');

const winSetupPath = value('win-setup');
const winPortablePath = value('win-portable');
const winVersionArg = value('win-version')?.trim().replace(/^v/i, '') ?? null;
const winCodeArg = value('win-code');
const winMandatory = flag('win-mandatory') || mandatory;

const hasAndroid = Boolean(apkPath);
const hasWindows = Boolean(winSetupPath || winPortablePath);

if (!hasAndroid && !hasWindows) {
  console.error(
    '用法:\n' +
      '  node tools/release/set-update.mjs --apk <apk> --version 0.8.7 --code 101 [--mandatory] [--notes "…"]\n' +
      '  [--win-setup <setup.exe>] [--win-portable <portable.zip>] [--win-version <ver>] [--win-code <num>] [--win-mandatory] [--dry]',
  );
  process.exit(2);
}

let existing = {};
try {
  existing = JSON.parse(await readFile(MANIFEST, 'utf8'));
} catch {
  existing = {};
}

const manifest = { ...existing };

if (hasAndroid) {
  if (!version || !Number.isInteger(code) || code <= 0) {
    console.error('写入 Android 更新需要提供有效的 --version 与正整数 --code');
    process.exit(2);
  }
  const apkMeta = await sha256File(apkPath, 'APK');
  manifest.version = version;
  manifest.versionCode = code;
  manifest.minVersionCode = mandatory ? code : 0;
  manifest.notes = notes ?? manifest.notes ?? '修复若干问题，提升稳定性。';
  manifest.apk_github = `https://github.com/extrisha/Sawayaka516/releases/download/${version}/app-release.apk`;
  manifest.apk_gitee = `https://dl.sawayaka516.top/${version}/app-release.apk`;
  manifest.sha256 = apkMeta.digest;
  console.log(`\nAPK: ${(apkMeta.size / 1048576).toFixed(2)} MB`);
} else if (notes != null) {
  manifest.notes = notes;
}

if (hasWindows) {
  const winVer = (winVersionArg || version || manifest.version || '').trim().replace(/^v/i, '');
  const winCode = winCodeArg ? Number(winCodeArg) : (Number.isInteger(code) && code > 0 ? code : manifest.versionCode);
  if (!winVer || !Number.isInteger(winCode) || winCode <= 0) {
    console.error('写入 Windows 更新需要提供有效的 --win-version / 正整数 --win-code（或 --version / --code）');
    process.exit(2);
  }

  const winEntry = {
    ...(existing.windows && typeof existing.windows === 'object' ? existing.windows : {}),
    version: winVer,
    versionCode: winCode,
    minVersionCode: winMandatory ? winCode : 0,
  };
  if (notes != null) {
    winEntry.notes = notes;
  }

  if (winSetupPath) {
    const setupMeta = await sha256File(winSetupPath, 'Windows 安装器');
    winEntry.setup_github = `https://github.com/extrisha/Sawayaka516/releases/download/${winVer}/litang-windows-x64-setup.exe`;
    winEntry.setup_cdn = `https://dl.sawayaka516.top/${winVer}/litang-windows-x64-setup.exe`;
    winEntry.setup_sha256 = setupMeta.digest;
    console.log(`Windows Setup: ${(setupMeta.size / 1048576).toFixed(2)} MB`);
  }
  if (winPortablePath) {
    const portableMeta = await sha256File(winPortablePath, 'Windows 便携包');
    winEntry.portable_github = `https://github.com/extrisha/Sawayaka516/releases/download/${winVer}/litang-windows-x64-portable.zip`;
    winEntry.portable_cdn = `https://dl.sawayaka516.top/${winVer}/litang-windows-x64-portable.zip`;
    winEntry.portable_sha256 = portableMeta.digest;
    console.log(`Windows Portable: ${(portableMeta.size / 1048576).toFixed(2)} MB`);
  }
  manifest.windows = winEntry;
}

console.log('\n即将写入 update.json:');
console.log(JSON.stringify(manifest, null, 2));

if (dry) {
  console.log('\n--dry：没有写文件');
  process.exit(0);
}

await writeFile(MANIFEST, JSON.stringify(manifest, null, 2) + '\n', 'utf8');
console.log(`\n已写入 ${MANIFEST}`);
