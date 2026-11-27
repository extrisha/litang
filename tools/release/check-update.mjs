#!/usr/bin/env node
// 发版后自查：清单里的下载地址到底通不通
//
// 用法：node tools/release/check-update.mjs
//
// 会检查：
//   1. update.json 本体是否可访问（GitHub / Gitee 两个源，App 就是这么取清单的）
//   2. 清单里的安装包地址（GitHub latest / Gitee 指定 tag / tag 换个 v 前缀）
//   3. 最新 Release 到底有没有挂附件（这是最常见的 404 来源）

import { readFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = join(__dirname, '..', '..');

const UA = 'Litang-Release-Check';
const localOnly = process.argv.includes('--local-only');
const SHA256_RE = /^[0-9a-f]{64}$/i;

const manifests = [
  'https://update.sawayaka516.top/update.json',
  'https://raw.githubusercontent.com/extrisha/Sawayaka516/main/update.json',
];

async function head(url) {
  try {
    const res = await fetch(url, {
      method: 'HEAD',
      redirect: 'manual',
      headers: { 'User-Agent': UA },
    });
    return { status: res.status, size: res.headers.get('content-length') };
  } catch (e) {
    return { status: 0, error: e.message };
  }
}

function ok(status) {
  return status >= 200 && status < 400;
}

let failed = 0;

const local = JSON.parse(await readFile(join(ROOT, 'update.json'), 'utf8'));
const pubspecRaw = await readFile(join(ROOT, 'pubspec.yaml'), 'utf8');
const pubMatch = pubspecRaw.match(/^version:\s*([^\s+]+)\+(\d+)/m);

console.log('=== 本地一致性 ===');
if (!pubMatch) {
  console.log('❌ pubspec.yaml 缺少合法的 version: X.Y.Z+N');
  failed++;
} else {
  const pubVer = pubMatch[1].trim();
  const pubCode = Number(pubMatch[2]);
  if (String(local.version ?? '').startsWith('v')) {
    console.log(`❌ update.json version 不能带 v 前缀: ${local.version}`);
    failed++;
  } else if (local.version !== pubVer || local.versionCode !== pubCode) {
    console.log(`❌ update.json (${local.version}+${local.versionCode}) 与 pubspec.yaml (${pubVer}+${pubCode}) 不一致`);
    failed++;
  } else {
    console.log(`✅ 版本同步 ${pubVer} (${pubCode})`);
  }
}

if (!SHA256_RE.test(String(local.sha256 ?? ''))) {
  console.log(`❌ update.json sha256 格式非法: ${local.sha256}`);
  failed++;
} else {
  console.log(`✅ sha256 格式合法 (${String(local.sha256).slice(0, 12)})`);
}

if (typeof local.notes !== 'string' || local.notes.trim().length === 0) {
  console.log('❌ update.json notes 为空');
  failed++;
} else {
  console.log(`✅ notes 非空 (${local.notes.length} 字符)`);
}

for (const key of ['apk_github', 'apk_gitee']) {
  const url = String(local[key] ?? '');
  if (!url.startsWith('https://') || !url.includes(`/${local.version}/`)) {
    console.log(`❌ ${key} 必须为 HTTPS 且包含版本路径 /${local.version}/: ${url}`);
    failed++;
  }
}

if (local.windows && typeof local.windows === 'object') {
  for (const key of ['setup_sha256', 'portable_sha256']) {
    const val = local.windows[key];
    if (val != null && String(val).trim() !== '' && !SHA256_RE.test(String(val))) {
      console.log(`❌ windows.${key} 格式非法: ${val}`);
      failed++;
    }
  }
}

if (localOnly) {
  console.log(failed === 0 ? '\n本地一致性检查通过' : `\n本地一致性检查有 ${failed} 项不通过`);
  process.exit(failed === 0 ? 0 : 1);
}

console.log('\n=== 清单 ===');
for (const url of manifests) {
  try {
    const res = await fetch(url, { headers: { 'User-Agent': UA } });
    const json = JSON.parse(await res.text());
    console.log(
      `${ok(res.status) ? '✅' : '❌'} ${url.includes('sawayaka516.top') ? 'pages ' : url.includes('gitee') ? 'gitee ' : 'github'} ` +
        `${json.version} (${json.versionCode}) min=${json.minVersionCode ?? 0} sha=${String(json.sha256).slice(0, 12)}`,
    );
    if (!ok(res.status)) failed++;
  } catch (e) {
    console.log(`❌ ${url} 取不到：${e.message}`);
    failed++;
  }
}

console.log('\n=== 安装包地址 ===');
const primary = [local.apk_github, local.apk_gitee].filter(Boolean);
if (local.windows && typeof local.windows === 'object') {
  for (const key of ['setup_github', 'setup_cdn', 'portable_github', 'portable_cdn']) {
    if (local.windows[key]) primary.push(local.windows[key]);
  }
}
let primaryOk = false;
let reachable = 0;

for (const url of primary) {
  const r = await head(url);
  const size = r.size ? ` ${(Number(r.size) / 1048576).toFixed(1)}MB` : '';
  if (r.status === 0) {
    // 本机网络到不了这个源（常见于 GitHub 直连），不代表 Release 有问题
    console.log(`⚠️  连接失败（本机网络？）  ${url}`);
    continue;
  }
  reachable++;
  console.log(`${ok(r.status) ? '✅' : '❌'} ${r.status}${size}  ${url}`);
  if (ok(r.status)) primaryOk = true;
  else failed++;
}

if (primary.length > 0 && reachable === 0) {
  console.log(`⚠️ 所有下载源（${primary.length} 个）都连不上，安装包地址这项跳过（请换网络后再查）`);
}

// tag 的 v 前缀是客户端会自动兜底的写法，主地址通了就不算问题
const m = /\/download\/([^/]+)\//.exec(local.apk_gitee ?? '');
if (m) {
  const tag = m[1];
  const alt = tag.startsWith('v') ? tag.slice(1) : `v${tag}`;
  const altUrl = local.apk_gitee.replace(m[0], `/download/${alt}/`);
  const r = await head(altUrl);
  const label = ok(r.status) ? '✅' : primaryOk ? '➖' : '❌';
  console.log(`${label} ${r.status}  ${altUrl}   ← 备选写法（客户端会自动试）`);
  if (!ok(r.status) && !primaryOk) failed++;
}

console.log('\n=== 最新 Release ===');
try {
  const res = await fetch(
    'https://api.github.com/repos/extrisha/Sawayaka516/releases?per_page=3',
    { headers: { 'User-Agent': UA, Accept: 'application/vnd.github+json' } },
  );
  const list = await res.json();
  // GitHub 未认证请求限流时回的是 `{ message: ... }` 而不是数组；
  // 不挡住就会抛「list.forEach is not a function」，看着像脚本坏了
  if (!res.ok || !Array.isArray(list)) {
    const reason =
      (list && (list.message || list.error)) || `HTTP ${res.status}`;
    throw new Error(`${reason}（顺便一提：未认证请求 60 次/小时，等一会儿再跑）`);
  }
  // 只要求「最新那个」有附件：latest 就是指向它，老版本空着无所谓
  list.forEach((rel, index) => {
    const assets = (rel.assets ?? []).map((a) => a.name).join(', ');
    const hasAsset = (rel.assets ?? []).length > 0;
    const mark = hasAsset ? '✅' : index === 0 ? '❌' : '➖';
    const note = hasAsset ? '' : index === 0 ? '（没有附件，latest 会 404）' : '（历史版本，忽略）';
    const title = rel.name ?? '（无标题）';
    console.log(`${mark} ${rel.tag_name}  ${title}  ${assets || '（无）'}${note}`);
    if (index === 0 && title !== `LiTang-${rel.tag_name}`) {
      console.log(`   ⚠ 标题建议改为 LiTang-${rel.tag_name}（只改标题，不影响下载）`);
    }
    if (!hasAsset && index === 0) failed++;
  });
} catch (e) {
  console.log(`❌ 查询 Release 失败：${e.message}`);
  failed++;
}

console.log(
  failed === 0
    ? '\n全部通过，更新链路是通的'
    : `\n有 ${failed} 项不通过 —— 最常见的原因是 Release 建好了但没传 APK（文件名要叫 app-release.apk）`,
);
process.exit(failed === 0 ? 0 : 1);
