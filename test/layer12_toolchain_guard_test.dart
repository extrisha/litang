import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String readText(String path) => File(path).readAsStringSync();

  group('1. 工程与发版配置契约', () {
    test('pubspec.yaml 与 update.json 版本号同步且格式合法', () {
      final pubspec = readText('pubspec.yaml');
      final pubMatch = RegExp(
        r'^version:\s*([^\s+]+)\+(\d+)',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(pubMatch, isNotNull, reason: 'pubspec.yaml 缺少合法 version 字段');
      final pubVersion = pubMatch!.group(1)!;
      final pubCode = int.parse(pubMatch.group(2)!);

      final update =
          jsonDecode(readText('update.json')) as Map<String, dynamic>;
      final updateVersion = update['version'] as String?;
      expect(updateVersion, isNotNull);
      expect(updateVersion!.startsWith('v'), isFalse, reason: '版本号严禁带 v 前缀');
      expect(updateVersion, pubVersion);
      expect(update['versionCode'], pubCode);

      final sha256 = update['sha256'] as String?;
      expect(sha256, matches(RegExp(r'^[0-9a-f]{64}$')));

      final notes = update['notes'] as String?;
      expect(notes, isNotNull);
      expect(notes!.trim(), isNotEmpty);

      for (final key in <String>['apk_github', 'apk_gitee']) {
        final url = update[key] as String?;
        expect(url, isNotNull);
        expect(url!.startsWith('https://'), isTrue, reason: '$key 必须为 HTTPS');
        expect(url, contains('/$pubVersion/'));
      }
    });

    test('.gitignore 与 analysis_options.yaml 保护关键边界', () {
      final gitignore = readText('.gitignore');
      for (final entry in <String>[
        '/dist/',
        '/docs/',
        '/build/',
        '/scratch/',
        'android/key.properties',
        '*.jks',
        '*.keystore',
      ]) {
        expect(gitignore, contains(entry), reason: '.gitignore 缺少 $entry');
      }

      final analysis = readText('analysis_options.yaml');
      expect(analysis, contains('package:flutter_lints/flutter.yaml'));
      expect(analysis, contains('build/**'));
      expect(analysis, contains('scratch/**'));
    });
  });

  group('2. 生成地图文件防漂移与共边守门', () {
    test('campus_labels.dart 含生成头注释、139 条记录且坐标在校园范围内', () {
      final src = readText('lib/data/campus_labels.dart');
      expect(src, contains('由 tools/map/georef_campus_map.py 生成，勿手改。'));

      final matches = RegExp(
        r"CampusLabel\(\s*name:\s*'((?:\\'|[^'])*)',\s*"
        r'anchor:\s*Offset\(([\d.]+),\s*([\d.]+)\),\s*'
        r'lat:\s*([\d.]+),\s*lng:\s*([\d.]+),?\s*\)',
      ).allMatches(src).toList();
      expect(matches, hasLength(139));

      for (final m in matches) {
        final lat = double.parse(m.group(4)!);
        final lng = double.parse(m.group(5)!);
        expect(lat, inInclusiveRange(31.28, 31.31));
        expect(lng, inInclusiveRange(121.53, 121.57));
      }
    });

    test('campus_tiles.dart 含生成头注释、30 块瓦片且相邻严格共边', () {
      final src = readText('lib/data/campus_tiles.dart');
      expect(src, contains('由 tools/map/georef_campus_map.py 生成，勿手改。'));

      final matches = RegExp(
        r"CampusTile\(\s*asset:\s*'([^']+)',\s*"
        r'south:\s*([\d.]+),\s*west:\s*([\d.]+),\s*'
        r'north:\s*([\d.]+),\s*east:\s*([\d.]+),?\s*\)',
      ).allMatches(src).toList();
      expect(matches, hasLength(30));

      final tiles = [
        for (final m in matches)
          (
            south: double.parse(m.group(2)!),
            west: double.parse(m.group(3)!),
            north: double.parse(m.group(4)!),
            east: double.parse(m.group(5)!),
          ),
      ];
      for (var row = 0; row < 6; row++) {
        for (var col = 0; col < 5; col++) {
          final cur = tiles[row * 5 + col];
          if (col < 4) {
            final next = tiles[row * 5 + col + 1];
            expect((cur.east - next.west).abs(), lessThan(1e-9));
          }
          if (row < 5) {
            final down = tiles[(row + 1) * 5 + col];
            expect((cur.south - down.north).abs(), lessThan(1e-9));
          }
        }
      }
    });
  });

  group('3. 发版脚本与安装器契约', () {
    test(
      'build_apk / build_windows / set-update / check-update / iss 关键约束',
      () {
        final buildApk = readText('tools/release/build_apk.mjs');
        expect(buildApk, contains('process.execPath'));
        expect(buildApk, contains('useShell: false'));
        expect(buildApk, contains("child.on('error'"));
        expect(buildApk, contains('split-abi'));

        final buildWin = readText('tools/release/build_windows.mjs');
        expect(buildWin, contains("child.on('error'"));

        final setUpdate = readText('tools/release/set-update.mjs');
        expect(setUpdate, contains('Number.isInteger'));
        expect(setUpdate, contains("replace(/^v/i, '')"));

        final checkUpdate = readText('tools/release/check-update.mjs');
        expect(checkUpdate, contains('--local-only'));
        expect(checkUpdate, contains('pubspec.yaml'));

        final iss = readText('tools/release/litang_setup.iss');
        expect(iss, contains('litang.exe'));
        expect(iss, contains('litang-windows-x64-setup'));
        expect(iss, contains('.installed'));
      },
    );
  });

  group('4. 通知同步脚本契约', () {
    test('fetch / check-stats 脚本契约完整', () {
      final fetchJs = readText('tools/notice-sync/fetch.mjs');
      expect(fetchJs, contains('todayBeijing'));
      expect(fetchJs, contains('8 * 3600 * 1000'));
      expect(fetchJs, contains('0x10ffff'));

      final checkStats = readText('tools/notice-sync/check-stats.mjs');
      expect(checkStats, isNot(contains("args[args.indexOf('--days') + 1]")));
    });

    test('公开仓库不保留 sync-notices.yml，所有工作流均禁止 self-hosted', () {
      expect(File('.github/workflows/sync-notices.yml').existsSync(), isFalse);

      final workflows = Directory('.github/workflows');
      if (workflows.existsSync()) {
        for (final file in workflows.listSync().whereType<File>()) {
          final path = file.path.toLowerCase();
          if (path.endsWith('.yml') || path.endsWith('.yaml')) {
            expect(
              readText(file.path),
              isNot(contains('self-hosted')),
              reason: file.path,
            );
          }
        }
      }
    });
  });

  group('5. 守门测试健康度', () {
    test('async_controller_test 中登记的已迁移页面均真实存在', () {
      final src = readText('test/async_controller_test.dart');
      final block = RegExp(r'const migrated = <String>\[([\s\S]*?)\];')
          .firstMatch(src)
          ?.group(1);
      expect(block, isNotNull);

      final paths = RegExp(r"'([^']+)'")
          .allMatches(block!)
          .map((m) => m.group(1)!)
          .toList();
      expect(paths, isNotEmpty);
      for (final path in paths) {
        expect(
          File(path).existsSync(),
          isTrue,
          reason: 'async_controller_test.migrated 中的文件不存在: $path',
        );
      }
    });
  });
}
