#!/usr/bin/env node
/**
 * 本地一键极速打包 Release APK 脚本
 *
 * 遵循项目规范文件 (tools/release/set-update.mjs 及 update.json)：
 * 1. 版本号统一不带 'v' 前缀（如 0.9.0，非 v0.9.0），保证 extrisha/litang Release Tag 与 update.json 严格对应；
 * 2. 安装包统一命名为 app-release.apk，保证 GitHub latest 与 dl.sawayaka516.top 下载直链可用；
 * 3. 100% 相对路径驱动，无任何机器环境绝对路径；
 * 4. 产物输出至 dist/app-release.apk 并生成 dist/app-release.apk.sha256；
 * 5. 可选联动 tools/release/set-update.mjs 自动更新 update.json 清单。
 *
 * 用法：
 *   node tools/release/build_apk.mjs
 *   node tools/release/build_apk.mjs --skip-test
 *   node tools/release/build_apk.mjs --update --notes "修复课表显示异常"
 */

import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFile, mkdir, readdir, readFile, stat, writeFile } from 'node:fs/promises';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = join(__dirname, '..', '..');
const DIST_DIR = join(ROOT, 'dist');
const PUBSPEC_PATH = join(ROOT, 'pubspec.yaml');
const RELATIVE_ROOT = relative(process.cwd(), ROOT) || '.';

const args = process.argv.slice(2);
const flag = (name) => args.includes(`--${name}`) || args.includes(`-${name[0]}`);
const value = (name) => {
  const prefix = `--${name}=`;
  const eq = args.find((a) => a.startsWith(prefix));
  if (eq) {
    const v = eq.slice(prefix.length);
    return v.length > 0 ? v : null;
  }
  const i = args.findIndex((a) => a === `--${name}` || a === `-${name[0]}`);
  if (i >= 0 && i + 1 < args.length && !args[i + 1].startsWith('--')) {
    return args[i + 1];
  }
  return null;
};

const skipTest = flag('skip-test');
const splitAbi = flag('split-abi');
const updateManifest = flag('update');
const notes = value('notes') ?? '修复已知问题，提升稳定性与流畅度。';

function runCmd(command, cmdArgs, { useShell = process.platform === 'win32' } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(command, cmdArgs, {
      cwd: ROOT,
      stdio: 'inherit',
      shell: useShell,
    });
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0) resolve();
      else reject(new Error(`命令 "${command} ${cmdArgs.join(' ')}" 退出码异常: ${code}`));
    });
  });
}

async function main() {
  if (splitAbi && updateManifest) {
    throw new Error('--split-abi 与 --update 不能同时使用：update.json 仅支持通用包 app-release.apk');
  }
  const startTime = Date.now();
  console.log('==================================================');
  console.log(' 🚀 理堂 LiTang Android Release 打包助手');
  console.log(` 📁 根目录: ${RELATIVE_ROOT} (纯相对定位)`);
  console.log('==================================================');

  // 1. 读取版本号（规范要求：绝不带 v 前缀）
  const pubspecRaw = await readFile(PUBSPEC_PATH, 'utf8');
  const match = pubspecRaw.match(/^version:\s*([^\s+]+)(?:\+([^\s+]+))?/m);
  if (!match) {
    throw new Error('无法从 pubspec.yaml 解析 version 字段！');
  }
  let versionName = match[1].trim();
  if (versionName.startsWith('v')) {
    versionName = versionName.slice(1);
  }
  const versionCode = match[2] || '1';

  console.log(`📌 当前版本: ${versionName} (Build ${versionCode}) [规范：不带 v]`);
  console.log(`🏷️ Release Tag: ${versionName}`);
  console.log(`📋 Release 标题: LiTang-${versionName}`);

  // 2. 静态分析与测试检查
  if (!skipTest) {
    console.log('\n🔍 正在执行静态代码分析 (dart analyze lib test)...');
    await runCmd('dart', ['analyze', 'lib', 'test']);
    console.log('✅ 静态代码分析通过');

    console.log('\n🧪 正在执行 Flutter 测试 (flutter test)...');
    await runCmd('flutter', ['test']);
    console.log('✅ Flutter 测试通过');
  } else {
    console.log('\n⚠️ 已跳过静态分析与测试 (--skip-test)');
  }

  // 3. 构建 APK
  console.log('\n🔨 正在编译 Release APK...');
  const flutterArgs = ['build', 'apk', '--release'];
  // 注入构建时间：同一版本号反复打包时，装到手机上能靠"关于"页的
  // 「构建于 …」分辨是不是最新那一次（曾经改完代码忘了重打包，装旧包排查半天）
  const buildStamp = new Date().toISOString();
  flutterArgs.push(`--dart-define=BUILD_STAMP=${buildStamp}`);
  console.log(`🕒 构建标识: ${buildStamp}`);
  flutterArgs.push(
    '--obfuscate',
    '--split-debug-info=build/app/outputs/symbols',
  );
  console.log('🛡️ 已启用 Dart 代码混淆与调试符号剥离 (--obfuscate --split-debug-info)');
  if (splitAbi) {
    flutterArgs.push('--split-per-abi');
    console.log('💡 已启用架构分包模式 (--split-per-abi)');
  }

  const buildStart = Date.now();
  await runCmd('flutter', flutterArgs);
  const buildSec = ((Date.now() - buildStart) / 1000).toFixed(1);
  console.log(`✅ Release APK 编译完成（耗时 ${buildSec} 秒）`);

  // 4. 收集产物并严格规范命名为 app-release.apk（分包模式逐个收集 app-*-release.apk）
  const apkOutDir = join(ROOT, 'build', 'app', 'outputs', 'flutter-apk');
  await mkdir(DIST_DIR, { recursive: true });

  if (splitAbi) {
    const entries = await readdir(apkOutDir);
    const splitApks = entries
      .filter((name) => /^app-.*-release\.apk$/i.test(name))
      .sort();
    if (splitApks.length === 0) {
      throw new Error(`未找到分包构建产物: ${apkOutDir}`);
    }
    const totalSec = ((Date.now() - startTime) / 1000).toFixed(1);
    console.log('\n==================================================');
    console.log(` 🎉 分包打包成功！总耗时: ${totalSec} 秒`);
    console.log('==================================================');
    for (const fileName of splitApks) {
      const src = join(apkOutDir, fileName);
      const dst = join(DIST_DIR, fileName);
      await copyFile(src, dst);
      const bytes = await readFile(dst);
      const sha256 = createHash('sha256').update(bytes).digest('hex');
      await writeFile(join(DIST_DIR, `${fileName}.sha256`), `${sha256}  ${fileName}\n`, 'utf8');
      const sizeMb = (bytes.length / (1024 * 1024)).toFixed(2);
      console.log(` 📦 dist/${fileName} (${sizeMb} MB)  sha256=${sha256}`);
    }
    return;
  }

  const sourceApk = join(apkOutDir, 'app-release.apk');
  const apkStat = await stat(sourceApk).catch(() => null);
  if (!apkStat || !apkStat.isFile()) {
    throw new Error(`未找到构建产物: ${sourceApk}`);
  }

  const targetApk = join(DIST_DIR, 'app-release.apk');
  await copyFile(sourceApk, targetApk);

  const apkBytes = await readFile(targetApk);
  const sha256 = createHash('sha256').update(apkBytes).digest('hex');
  const sha256Path = join(DIST_DIR, 'app-release.apk.sha256');
  await writeFile(sha256Path, `${sha256}  app-release.apk\n`, 'utf8');

  const sizeMb = (apkStat.size / (1024 * 1024)).toFixed(2);
  const totalSec = ((Date.now() - startTime) / 1000).toFixed(1);

  console.log('\n==================================================');
  console.log(` 🎉 打包成功！总耗时: ${totalSec} 秒`);
  console.log('==================================================');
  console.log(` 📦 规范命名产物: dist/app-release.apk (统一命名规范)`);
  console.log(` 📏 文件大小    : ${sizeMb} MB (${apkStat.size.toLocaleString()} 字节)`);
  console.log(` 🔑 SHA-256     : ${sha256}`);
  console.log(` 📄 校验和文件  : dist/app-release.apk.sha256`);

  // 5. 可选更新 update.json（关闭 shell，防止含空格/换行的中文 notes 被 cmd.exe 截断）
  if (updateManifest) {
    console.log('\n📝 正在同步写入 update.json...');
    const setUpdateScript = join(__dirname, 'set-update.mjs');
    await runCmd(
      process.execPath,
      [
        setUpdateScript,
        '--apk', targetApk,
        '--version', versionName,
        '--code', versionCode,
        '--notes', notes,
      ],
      { useShell: false },
    );
  }

  console.log('\n--------------------------------------------------');
  console.log('⚠️ 发版与上传规范提示：');
  console.log(`   1. Release Tag 必须为: ${versionName}（严禁加 v 前缀，与 extrisha/litang 的 Release 下载路径严格一致）`);
  console.log(`   2. Release 标题建议为: LiTang-${versionName}`);
  console.log(`   3. 上传附件文件名必须为: app-release.apk`);
  console.log('--------------------------------------------------');
}

main().catch((err) => {
  console.error('\n❌ 打包流程中断:', err.message || err);
  process.exit(1);
});
