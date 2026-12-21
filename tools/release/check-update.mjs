#!/usr/bin/env node
// 发版后自查：清单与 Release 附件校验（默认不刷 GitHub 下载计数）
//
// 用法：
//   node tools/release/check-update.mjs               # 默认：清单 + GitHub Releases API 零计数校验
//   node tools/release/check-update.mjs --local-only  # 仅校验本地 pubspec.yaml 与 update.json
//   node tools/release/check-update.mjs --probe-links # 额外对 GitHub / CDN 直链发 HEAD 探活（会触发 download_count +2）
//
// 会检查：
//   1. 本地 pubspec.yaml 与 update.json 版本号/SHA-256/notes 一致性
//   2. update.json 线上本体是否可访问且与本地版本同步（Pages / GitHub raw）
//   3. 通过 GitHub Releases API 零计数校验目标 Release 附件状态、大小、URL 与 SHA-256 digest
//   4. 仅在传入 --probe-links（或 --check-links）时才对直链发 HEAD 请求探活

import { readFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = join(__dirname, '..', '..');

const UA = 'Litang-Release-Check';
const localOnly = process.argv.includes('--local-only');
const probeLinks =
  process.argv.includes('--probe-links') ||
  process.argv.includes('--check-links');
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
    const source = url.includes('sawayaka516.top')
      ? 'pages '
      : url.includes('gitee')
        ? 'gitee '
        : 'github';
    const matched =
      json.version === local.version && json.versionCode === local.versionCode;
    const isOk = ok(res.status) && matched;
    const suffix = matched
      ? ''
      : `  ← 与本地 ${local.version} (${local.versionCode}) 不一致`;
    console.log(
      `${isOk ? '✅' : '❌'} ${source} ` +
        `${json.version} (${json.versionCode}) min=${json.minVersionCode ?? 0} sha=${String(json.sha256).slice(0, 12)}${suffix}`,
    );
    if (!isOk) failed++;
  } catch (e) {
    console.log(`❌ ${url} 取不到：${e.message}`);
    failed++;
  }
}

console.log('\n=== Release 附件（API 零计数校验） ===');
const apiHeaders = {
  'User-Agent': UA,
  Accept: 'application/vnd.github+json',
};
const ghToken = process.env.GITHUB_TOKEN || process.env.GH_TOKEN;
if (ghToken) {
  apiHeaders.Authorization = `Bearer ${ghToken}`;
}

let releaseList = null;
try {
  const res = await fetch(
    'https://api.github.com/repos/extrisha/Sawayaka516/releases?per_page=5',
    { headers: apiHeaders },
  );
  const list = await res.json();
  // GitHub 未认证请求限流时回的是 `{ message: ... }` 而不是数组；
  // 不挡住就会抛「list.forEach is not a function」，看着像脚本坏了
  if (!res.ok || !Array.isArray(list)) {
    const reason =
      (list && (list.message || list.error)) || `HTTP ${res.status}`;
    throw new Error(`${reason}（顺便一提：未认证请求 60 次/小时，可设 GH_TOKEN 或稍后再跑）`);
  }
  releaseList = list;
  const target = list.find((r) => r.tag_name === local.version);
  if (!target) {
    console.log(`❌ 未找到 tag=${local.version} 的 Release`);
    failed++;
  } else if (target.draft) {
    console.log(`❌ Release ${local.version} 仍为草稿（draft=true），尚未正式发布`);
    failed++;
  } else {
    const title = target.name ?? '（无标题）';
    if (title !== `LiTang-${target.tag_name}`) {
      console.log(`⚠ 标题建议改为 LiTang-${target.tag_name}（当前: ${title}）`);
    }
    const expectedAssets = [
      {
        name: 'app-release.apk',
        url: local.apk_github,
        sha256: local.sha256,
      },
    ];
    if (local.windows && typeof local.windows === 'object') {
      if (local.windows.setup_github) {
        expectedAssets.push({
          name: 'litang-windows-x64-setup.exe',
          url: local.windows.setup_github,
          sha256: local.windows.setup_sha256,
        });
      }
      if (local.windows.portable_github) {
        expectedAssets.push({
          name: 'litang-windows-x64-portable.zip',
          url: local.windows.portable_github,
          sha256: local.windows.portable_sha256,
        });
      }
    }
    const assetsByName = new Map(
      (target.assets ?? []).map((a) => [a.name, a]),
    );
    for (const exp of expectedAssets) {
      const asset = assetsByName.get(exp.name);
      if (!asset) {
        console.log(`❌ 缺少附件: ${exp.name}`);
        failed++;
        continue;
      }
      const sizeMb = `${(Number(asset.size ?? 0) / 1048576).toFixed(1)}MB`;
      const issues = [];
      if (asset.state !== 'uploaded') {
        issues.push(`state=${asset.state}`);
      }
      if (!(Number(asset.size ?? 0) > 0)) {
        issues.push('size=0');
      }
      if (exp.url && asset.browser_download_url !== exp.url) {
        issues.push(`url不匹配(${asset.browser_download_url})`);
      }
      let digestInfo = '';
      if (typeof asset.digest === 'string' && asset.digest.startsWith('sha256:') && exp.sha256) {
        const remoteSha = asset.digest.slice('sha256:'.length).toLowerCase();
        const localSha = String(exp.sha256).toLowerCase();
        if (remoteSha !== localSha) {
          issues.push(`sha256不一致(远端 ${remoteSha.slice(0, 12)} != 本地 ${localSha.slice(0, 12)})`);
        } else {
          digestInfo = `  sha=${remoteSha.slice(0, 12)}✓`;
        }
      }
      if (issues.length > 0) {
        console.log(`❌ ${exp.name} (${sizeMb})  ${issues.join(' / ')}`);
        failed++;
      } else {
        console.log(`✅ ${exp.name} (${sizeMb})${digestInfo}`);
      }
    }
  }
} catch (e) {
  console.log(`❌ 查询 Release 失败：${e.message}`);
  failed++;
}

console.log('\n=== 安装包直链探活 ===');
if (!probeLinks) {
  console.log(
    'ℹ️ 已默认跳过 HEAD 探活（避免触发 GitHub Release download_count +2；如需实测直链与 CDN 连通性，请加 --probe-links）',
  );
} else {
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
}

console.log('\n=== 最新 Release ===');
if (releaseList) {
  // 只要求「最新那个」有附件：latest 就是指向它，老版本空着无所谓
  releaseList.slice(0, 3).forEach((rel, index) => {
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
}

console.log(
  failed === 0
    ? '\n全部通过，更新链路是通的'
    : `\n有 ${failed} 项不通过 —— 最常见的原因是 Release 建好了但没传 APK（文件名要叫 app-release.apk）`,
);
process.exit(failed === 0 ? 0 : 1);
