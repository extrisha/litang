#!/usr/bin/env node
import { generateKeyPairSync } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function parseArgs(argv) {
  const args = { out: '', keyId: 'primary-2026', force: false };
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    if (token === '--out' && argv[i + 1]) {
      args.out = argv[++i];
    } else if (token === '--key-id' && argv[i + 1]) {
      args.keyId = argv[++i];
    } else if (token === '--force') {
      args.force = true;
    }
  }
  return args;
}

const args = parseArgs(process.argv.slice(2));
if (!args.out) {
  console.error(
    '用法: node tools/plugin/keygen.mjs --out <private.pem> [--key-id primary-2026] [--force]',
  );
  process.exit(1);
}

const outPath = path.resolve(args.out);
if (fs.existsSync(outPath) && !args.force) {
  console.error(`目标私钥文件已存在（加 --force 可覆盖）：${outPath}`);
  process.exit(1);
}

const { publicKey, privateKey } = generateKeyPairSync('rsa', {
  modulusLength: 3072,
  publicKeyEncoding: { type: 'spki', format: 'pem' },
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
});

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, privateKey, { encoding: 'utf8', mode: 0o600 });

console.log(`私钥已写入（严禁提交到仓库，请妥善备份）：${outPath}`);
console.log('\n请将以下公钥配置到 lib/data/ext/ext_verifier.dart 的 ExtVerifier.trustedPublicKeys：\n');
console.log(`  '${args.keyId}': '''`);
console.log(publicKey.trim());
console.log(`''',`);
