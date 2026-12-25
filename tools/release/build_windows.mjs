#!/usr/bin/env node
/**
 * 本地一键打包 Windows Release 产物脚本（便携压缩包 + Inno Setup 安装器）
 *
 * 遵循项目规范：
 * 1. 仅打包 Release 产物（Debug 产物不进入 dist/）；
 * 2. 读取 pubspec.yaml 版本号并注入 BUILD_STAMP；
 * 3. 验证 litang.exe、litang_pdf_trim.dll 与桌面字体均存在；
 * 4. 打包输出 dist/litang-windows-x64-portable.zip（内含 litang/ 顶层目录）及 .sha256；
 * 5. 若本机已安装 Inno Setup 6 (ISCC.exe) 且未传 --skip-installer，
 *    同步编译输出 dist/litang-windows-x64-setup.exe 及 .sha256。
 *
 * 用法：
 *   node tools/release/build_windows.mjs
 *   node tools/release/build_windows.mjs --skip-test
 *   node tools/release/build_windows.mjs --skip-installer
 *   node tools/release/build_windows.mjs --require-installer
 *   node tools/release/build_windows.mjs --update --notes "…"
 */

import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { cp, mkdir, mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = join(__dirname, '..', '..');
const DIST_DIR = join(ROOT, 'dist');
const PUBSPEC_PATH = join(ROOT, 'pubspec.yaml');
const ISS_PATH = join(__dirname, 'litang_setup.iss');
const RELATIVE_ROOT = relative(process.cwd(), ROOT) || '.';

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

const skipTest = flag('skip-test') || args.includes('-s');
const skipBuild = flag('skip-build');
const skipInstaller = flag('skip-installer');
const requireInstaller = flag('require-installer');
const updateManifest = flag('update');
const notes = value('notes');

function runCmd(
  command,
  cmdArgs,
  { useShell = process.platform === 'win32', env } = {},
) {
  return new Promise((resolve, reject) => {
    const child = spawn(command, cmdArgs, {
      cwd: ROOT,
      stdio: 'inherit',
      shell: useShell,
      env: env ? { ...process.env, ...env } : process.env,
    });
    child.on('error', reject);
    child.on('close', (code) => {
      if (code === 0) resolve();
      else reject(new Error(`命令 "${command} ${cmdArgs.join(' ')}" 退出码异常: ${code}`));
    });
  });
}

async function fileExists(path) {
  const info = await stat(path).catch(() => null);
  return Boolean(info && info.isFile());
}

async function findIscc() {
  const candidates = [
    process.env.ISCC_EXE,
    'C:\\Program Files (x86)\\Inno Setup 6\\ISCC.exe',
    'C:\\Program Files\\Inno Setup 6\\ISCC.exe',
    process.env.LOCALAPPDATA
      ? join(process.env.LOCALAPPDATA, 'Programs', 'Inno Setup 6', 'ISCC.exe')
      : null,
  ].filter(Boolean);
  for (const candidate of candidates) {
    if (await fileExists(candidate)) return candidate;
  }
  return null;
}

async function writeSha256(filePath, fileName) {
  const bytes = await readFile(filePath);
  const sha256 = createHash('sha256').update(bytes).digest('hex');
  await writeFile(`${filePath}.sha256`, `${sha256}  ${fileName}\n`, 'utf8');
  return { sha256, sizeMb: (bytes.length / (1024 * 1024)).toFixed(2) };
}

async function main() {
  const startTime = Date.now();
  console.log('==================================================');
  console.log(' 🚀 理堂 LiTang Windows Release 打包助手');
  console.log(` 📁 根目录: ${RELATIVE_ROOT}`);
  console.log('==================================================');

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
  console.log(`📌 当前版本: ${versionName} (Build ${versionCode})`);

  if (!skipTest) {
    console.log('\n🔍 正在执行静态代码分析 (dart analyze lib test)...');
    await runCmd('dart', ['analyze', 'lib', 'test']);
    console.log('✅ 静态代码分析通过');

    console.log('\n🧪 正在执行 Flutter 测试 (flutter test)...');
    await runCmd('flutter', ['test']);
    console.log('✅ Flutter 测试通过');

    console.log('\n🦀 正在执行 Rust 单元测试 (cargo test)...');
    await runCmd('cargo', [
      'test',
      '--manifest-path',
      'native/pdf_trim/Cargo.toml',
    ]);
    console.log('✅ Rust 单元测试通过');
  } else {
    console.log('\n⚠️ 已跳过测试与静态分析 (--skip-test)');
  }

  if (!skipBuild) {
    console.log('\n🔨 正在编译 Windows Release...');
    const buildStamp = new Date().toISOString();
    const buildStart = Date.now();
    await runCmd('flutter', [
      'build',
      'windows',
      '--release',
      `--dart-define=BUILD_STAMP=${buildStamp}`,
    ]);
    const buildSec = ((Date.now() - buildStart) / 1000).toFixed(1);
    console.log(`✅ Windows Release 编译完成（耗时 ${buildSec} 秒）`);
  } else {
    console.log('\n⚠️ 已跳过编译，直接复用现有 Release 产物 (--skip-build)');
  }

  const releaseDir = join(ROOT, 'build', 'windows', 'x64', 'runner', 'Release');
  // 清理改名前遗留的旧可执行文件、旧命名压缩包与已替换的 Medium 字体，避免打入新包
  await rm(join(releaseDir, 'project_usst.exe'), { force: true });
  await rm(join(releaseDir, 'data', 'fonts', 'NotoSansSC-Medium.otf'), {
    force: true,
  });
  await rm(join(DIST_DIR, 'litang-windows-x64.zip'), { force: true });
  await rm(join(DIST_DIR, 'litang-windows-x64.zip.sha256'), { force: true });
  for (const requiredFile of [
    'litang.exe',
    'litang_pdf_trim.dll',
    join('data', 'fonts', 'NotoSansSC-Regular.otf'),
    join('data', 'fonts', 'NotoSansSC-SemiBold.otf'),
    join('data', 'fonts', 'NotoSansSC-Bold.otf'),
  ]) {
    const filePath = join(releaseDir, requiredFile);
    if (!(await fileExists(filePath))) {
      throw new Error(`缺少 Release 产物: ${filePath}`);
    }
  }

  await mkdir(DIST_DIR, { recursive: true });
  const portableName = 'litang-windows-x64-portable.zip';
  const targetZip = join(DIST_DIR, portableName);
  const stageRoot = await mkdtemp(join(tmpdir(), 'litang-win-pack-'));
  const stageAppDir = join(stageRoot, 'litang');

  try {
    await cp(releaseDir, stageAppDir, { recursive: true });
    await rm(targetZip, { force: true });
    console.log(`\n📦 正在压缩输出便携包 dist/${portableName}...`);
    await runCmd(
      'powershell.exe',
      [
        '-NoProfile',
        '-Command',
        'Compress-Archive -LiteralPath $env:LITANG_ZIP_SRC -DestinationPath $env:LITANG_ZIP_DEST',
      ],
      {
        useShell: false,
        env: {
          LITANG_ZIP_SRC: stageAppDir,
          LITANG_ZIP_DEST: targetZip,
        },
      },
    );
  } finally {
    await rm(stageRoot, { recursive: true, force: true });
  }
  const portableMeta = await writeSha256(targetZip, portableName);

  let setupMeta = null;
  const setupName = 'litang-windows-x64-setup.exe';
  const targetSetup = join(DIST_DIR, setupName);
  if (!skipInstaller) {
    const iscc = await findIscc();
    if (iscc) {
      console.log(`\n🛠️ 正在编译安装器 dist/${setupName}...`);
      await runCmd(
        iscc,
        [
          `/DMyAppVersion=${versionName}`,
          `/DSourceDir=${releaseDir}`,
          `/DOutputDir=${DIST_DIR}`,
          ISS_PATH,
        ],
        { useShell: false },
      );
      if (!(await fileExists(targetSetup))) {
        throw new Error(`安装器未生成: ${targetSetup}`);
      }
      setupMeta = await writeSha256(targetSetup, setupName);
    } else {
      const msg =
        '未检测到 Inno Setup 6 (ISCC.exe)，跳过安装器打包。\n' +
        '   如需生成安装器，请运行: winget install JRSoftware.InnoSetup';
      if (requireInstaller) {
        throw new Error(msg);
      }
      console.log(`\n⚠️ ${msg}`);
    }
  }

  const totalSec = ((Date.now() - startTime) / 1000).toFixed(1);
  console.log('\n==================================================');
  console.log(`🎉 打包完成！（总耗时 ${totalSec} 秒）`);
  console.log(`📦 便携包: dist/${portableName} (${portableMeta.sizeMb} MB)`);
  console.log(`🔐 SHA-256: ${portableMeta.sha256}`);
  if (setupMeta) {
    console.log(`💿 安装器: dist/${setupName} (${setupMeta.sizeMb} MB)`);
    console.log(`🔐 SHA-256: ${setupMeta.sha256}`);
  }
  console.log('==================================================');

  if (updateManifest) {
    console.log('\n📝 正在同步写入 update.json...');
    const setUpdateScript = join(__dirname, 'set-update.mjs');
    const setArgs = [
      setUpdateScript,
      '--win-portable',
      targetZip,
      '--win-version',
      versionName,
      '--win-code',
      versionCode,
    ];
    if (setupMeta) {
      setArgs.push('--win-setup', targetSetup);
    }
    if (notes != null) {
      setArgs.push('--notes', notes);
    }
    await runCmd(process.execPath, setArgs, { useShell: false });
  }

  console.log('\n--------------------------------------------------');
  console.log('⚠️ 发版与上传规范提示：');
  console.log(`   1. Release Tag 必须为: ${versionName}（严禁加 v 前缀，与 extrisha/litang 的 Release 下载路径严格一致）`);
  console.log(`   2. Release 标题建议为: LiTang-${versionName}`);
  console.log(
    `   3. 上传附件文件名必须为: ${portableName}${setupMeta ? `、${setupName}` : ''}`,
  );
  console.log('--------------------------------------------------');
}

main().catch((err) => {
  console.error('\n❌ 打包失败:', err.message);
  process.exit(1);
});
