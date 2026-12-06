#!/usr/bin/env node
import { generateKeyPairSync } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function parseArgs(argv) {
  const args = { out: '', pqOut: '', keyId: 'primary-2026', force: false };
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    if (token === '--out' && argv[i + 1]) {
      args.out = argv[++i];
    } else if (token === '--pq-out' && argv[i + 1]) {
      args.pqOut = argv[++i];
    } else if (token === '--key-id' && argv[i + 1]) {
      args.keyId = argv[++i];
    } else if (token === '--force') {
      args.force = true;
    }
  }
  return args;
}

const args = parseArgs(process.argv.slice(2));
if (!args.out && !args.pqOut) {
  console.error(
    '用法: node tools/plugin/keygen.mjs [--out <rsa-private.pem>] [--pq-out <pq-private.pem>] [--key-id primary-2026] [--force]',
  );
  process.exit(1);
}

const targets = [];
if (args.out) targets.push({ kind: 'rsa', file: path.resolve(args.out) });
if (args.pqOut) targets.push({ kind: 'pq', file: path.resolve(args.pqOut) });

for (const t of targets) {
  if (fs.existsSync(t.file) && !args.force) {
    console.error(`目标私钥文件已存在（加 --force 可覆盖）：${t.file}`);
    process.exit(1);
  }
}

if (args.out) {
  const outPath = path.resolve(args.out);
  const { publicKey, privateKey } = generateKeyPairSync('rsa', {
    modulusLength: 3072,
    publicKeyEncoding: { type: 'spki', format: 'pem' },
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  });

  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, privateKey, { encoding: 'utf8', mode: 0o600 });

  console.log(`RSA-3072 私钥已写入（严禁提交到仓库，请妥善备份）：${outPath}`);
  console.log('\n请将以下 RSA 公钥配置到 lib/data/ext/ext_verifier.dart 的 ExtVerifier.trustedPublicKeys：\n');
  console.log(`  '${args.keyId}': '''`);
  console.log(publicKey.trim());
  console.log(`''',`);
}

if (args.pqOut) {
  const pqOutPath = path.resolve(args.pqOut);
  const { publicKey, privateKey } = generateKeyPairSync('ml-dsa-65', {
    publicKeyEncoding: { type: 'spki', format: 'pem' },
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  });

  fs.mkdirSync(path.dirname(pqOutPath), { recursive: true });
  fs.writeFileSync(pqOutPath, privateKey, { encoding: 'utf8', mode: 0o600 });

  console.log(`\nML-DSA-65 (FIPS 204) 私钥已写入（严禁提交到仓库，请妥善备份）：${pqOutPath}`);
  console.log('\n请将以下 ML-DSA-65 公钥配置到 lib/data/ext/ext_verifier.dart 的 ExtVerifier.trustedPqPublicKeys：\n');
  console.log(`  '${args.keyId}': '''`);
  console.log(publicKey.trim());
  console.log(`''',`);
}
