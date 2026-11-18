import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/data/cache_store.dart';

void main() {
  group('CacheEntry', () {
    test('TTL 判断', () {
      final fresh = CacheEntry(data: 1, savedAt: DateTime.now());
      expect(fresh.isFresh(const Duration(minutes: 5)), isTrue);
      expect(fresh.isStale(const Duration(minutes: 5)), isFalse);

      final old = CacheEntry(
        data: 1,
        savedAt: DateTime.now().subtract(const Duration(hours: 2)),
      );
      expect(old.isFresh(const Duration(hours: 1)), isFalse);
      expect(old.isStale(const Duration(hours: 1)), isTrue);
    });
  });

  group('CacheStore 序列化', () {
    test('新格式带时间戳', () {
      final savedAt = DateTime(2026, 10, 25, 12, 30);
      final entry = CacheStore.decode(
        CacheStore.encode(<String, dynamic>{'a': 1}, savedAt),
      );
      expect(entry, isNotNull);
      expect(entry!.savedAt, savedAt);
      expect((entry.data as Map)['a'], 1);
    });

    test('旧格式（整个 JSON 就是数据）也能读，但一定算过期', () {
      final entry = CacheStore.decode('[{"id":"1","name":"高等数学"}]');
      expect(entry, isNotNull);
      expect(entry!.data, isA<List<dynamic>>());
      expect(entry.isFresh(const Duration(days: 3650)), isFalse);
    });

    test('坏数据返回 null 而不是抛异常', () {
      expect(CacheStore.decode('not json'), isNull);
      expect(CacheStore.decode(''), isNull);
    });
  });

  group('CacheStore 文件后端', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('litang_cache_test');
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
    });

    tearDown(() async {
      CacheStore.directoryOverride = null;
      CacheStore.clearMemory();
      if (await tempDir.exists()) {
        for (var attempt = 0; ; attempt++) {
          try {
            await tempDir.delete(recursive: true);
            break;
          } on FileSystemException catch (error) {
            // Windows can briefly retain sharing locks on completed test files.
            // Directory-not-empty is retried only when no files remain.
            final code = error.osError?.errorCode;
            if (!Platform.isWindows ||
                (code != 32 && code != 145) ||
                attempt >= 2 ||
                (code == 145 &&
                    await tempDir
                        .list(recursive: true)
                        .any((entry) => entry is File))) {
              rethrow;
            }
            await Future<void>.delayed(
              Duration(milliseconds: 100 * (attempt + 1)),
            );
          }
        }
      }
    });

    test('写入后清掉内存也能从磁盘读回', () async {
      await CacheStore.write('demo_key', <String, dynamic>{'x': 2});

      CacheStore.clearMemory();
      final entry = await CacheStore.read('demo_key');

      expect(entry, isNotNull);
      expect((entry!.data as Map)['x'], 2);
      expect(entry.isFresh(const Duration(minutes: 1)), isTrue);
    });

    test('删除后读不到', () async {
      await CacheStore.write('gone', <String>['a']);
      await CacheStore.remove('gone');
      CacheStore.clearMemory();
      expect(await CacheStore.read('gone'), isNull);
    });

    test('没写过的 key 返回 null', () async {
      expect(await CacheStore.read('never'), isNull);
    });

    test('编码写入和删除在途时，读取等待最新磁盘状态', () async {
      await CacheStore.write('ordered', 'old');
      final gate = Completer<Directory>();
      CacheStore.directoryOverride = () => gate.future;
      final writing = CacheStore.writeEncoded(
        'ordered',
        CacheStore.encode('new', DateTime.now()),
      );
      final reading = CacheStore.read('ordered');
      gate.complete(tempDir);
      await writing;
      expect((await reading)?.data, 'new');
      final removing = CacheStore.remove('ordered');
      expect(await CacheStore.read('ordered'), isNull);
      await removing;
    });

    test('要求持久化的写入失败不能留下一份虚假的内存快照', () async {
      await CacheStore.write('durable', 'old');
      CacheStore.directoryOverride = () async =>
          throw const FileSystemException('disk unavailable');
      await expectLater(
        CacheStore.write('durable', 'unsaved', requirePersistence: true),
        throwsA(isA<FileSystemException>()),
      );
      CacheStore.directoryOverride = () async => tempDir;
      expect((await CacheStore.read('durable'))?.data, 'old');
    });

    test('旧写入失败不会清除排队中的新快照', () async {
      final gate = Completer<Directory>();
      CacheStore.directoryOverride = () => gate.future;
      final failed = CacheStore.write(
        'race',
        'failed',
        requirePersistence: true,
      );
      final assertion = expectLater(
        failed,
        throwsA(isA<FileSystemException>()),
      );
      await Future<void>.delayed(Duration.zero);
      final next = CacheStore.write('race', 'new', requirePersistence: true);
      CacheStore.directoryOverride = () async => tempDir;
      gate.completeError(const FileSystemException('disk unavailable'));
      await assertion;
      await next;
      expect((await CacheStore.read('race'))?.data, 'new');
      CacheStore.clearMemory();
      expect((await CacheStore.read('race'))?.data, 'new');
    });

    test('要求持久化的删除失败会报告错误且保留磁盘原件', () async {
      await CacheStore.write('remove_failed', 'keep');
      CacheStore.directoryOverride = () async =>
          throw const FileSystemException('disk unavailable');
      await expectLater(
        CacheStore.remove('remove_failed', requirePersistence: true),
        throwsA(isA<FileSystemException>()),
      );
      CacheStore.directoryOverride = () async => tempDir;
      expect((await CacheStore.read('remove_failed'))?.data, 'keep');
    });

    test('LRU 内存容量限制生效，超出时淘汰最久未访问条目', () async {
      final oldLimit = CacheStore.maxMemoryEntries;
      CacheStore.maxMemoryEntries = 2;
      CacheStore.clearMemory();
      try {
        await CacheStore.write('k1', 'val1');
        await CacheStore.write('k2', 'val2');
        // 访问 k1 使其变为最近使用
        await CacheStore.read('k1');
        // 写入 k3，容量为 2 时应淘汰 k2
        await CacheStore.write('k3', 'val3');

        // 删除磁盘上的 k2 文件，以验证其是否已从内存驱逐
        final dir = tempDir;
        final fileK2 = File('${dir.path}/cache/k2.json');
        if (await fileK2.exists()) {
          await fileK2.delete();
        }
        // 因为 k2 已被内存淘汰且磁盘文件被删，应该读不到
        expect(await CacheStore.read('k2'), isNull);

        // 而 k1 仍在内存中（即使删除磁盘文件也能读到）
        final fileK1 = File('${dir.path}/cache/k1.json');
        if (await fileK1.exists()) {
          await fileK1.delete();
        }
        final entryK1 = await CacheStore.read('k1');
        expect(entryK1?.data, 'val1');
      } finally {
        CacheStore.maxMemoryEntries = oldLimit;
        CacheStore.clearMemory();
      }
    });
  });

  group('磁盘缓存清理（enforceRetention）', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('litang_cache_gc');
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
    });

    tearDown(() async {
      CacheStore.directoryOverride = null;
      CacheStore.clearMemory();
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {
          // Windows 上偶发占用，测试不因清理失败报错
        }
      }
    });

    // 缓存文件没人删就会一直躺着：这里锁死「过期的删、长驻的留」。
    Future<File> writeFile(
      String name, {
      required Duration age,
      String body = '{}',
    }) async {
      final cacheDir = Directory('${tempDir.path}/cache')
        ..createSync(recursive: true);
      final file = File('${cacheDir.path}/$name')..writeAsStringSync(body);
      await file.setLastModified(DateTime.now().subtract(age));
      return file;
    }

    test('过期文件删掉，长驻项与新鲜缓存保留', () async {
      final oldExam = await writeFile(
        'life_exams_v1_2024-2025-1_2023001.json',
        age: const Duration(days: 40),
      );
      final freshExam = await writeFile(
        'life_exams_v1_2025-2026-1_2023001.json',
        age: const Duration(days: 1),
      );
      final appearance = await writeFile(
        'usst_appearance_v1.json',
        age: const Duration(days: 400),
      );
      final calibration = await writeFile(
        'map.calibration.v1.json',
        age: const Duration(days: 400),
      );
      final prefs = await writeFile(
        'notice_prefs_v2.json',
        age: const Duration(days: 400),
      );

      final deleted = await CacheStore.enforceRetention();
      expect(deleted, 1);
      expect(oldExam.existsSync(), isFalse);
      expect(freshExam.existsSync(), isTrue);
      expect(appearance.existsSync(), isTrue, reason: '外观是要长期保存的');
      expect(calibration.existsSync(), isTrue, reason: '地图校准不是拉一次就有');
      expect(prefs.existsSync(), isTrue, reason: '提示偏好不是缓存');
    });

    test('文件数超上限时按最旧优先删到限额', () async {
      // a0 最新（1 小时前），a4 最旧（5 小时前）
      for (var i = 0; i < 5; i++) {
        await writeFile(
          'course_info_2025-2026-1_a$i.json',
          age: Duration(hours: i + 1),
        );
      }
      final deleted = await CacheStore.enforceRetention(maxFiles: 2);
      expect(deleted, 3);
      final cacheDir = Directory('${tempDir.path}/cache');
      final left = cacheDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .map((f) => f.uri.pathSegments.last)
          .toSet();
      expect(
        left,
        containsAll(<String>[
          'course_info_2025-2026-1_a0.json',
          'course_info_2025-2026-1_a1.json',
        ]),
        reason: '留下的应是最新的两份',
      );
    });

    test('崩溃残留的 .tmp 会被清掉，非缓存文件不碰', () async {
      final tmp = await writeFile(
        'life_todos_v1.123.tmp',
        age: const Duration(days: 2),
      );
      final freshTmp = await writeFile(
        'life_todos_v1.456.tmp',
        age: const Duration(minutes: 1),
      );
      final other = await writeFile(
        'README.txt',
        age: const Duration(days: 90),
      );

      await CacheStore.enforceRetention();
      expect(tmp.existsSync(), isFalse);
      expect(freshTmp.existsSync(), isTrue, reason: '刚写的临时文件可能正在用');
      expect(other.existsSync(), isTrue, reason: '不是 .json 的不归它管');
    });

    test('cacheSize 与 clearCache 只清临时缓存并保留长驻项和内存安全数据', () async {
      await CacheStore.write('notice_list_v1', <String>['a', 'b']);
      await CacheStore.write('usst_appearance', <String, String>{
        'mode': 'dark',
      });
      await CacheStore.write('map.calibration.v1', <String, int>{'x': 1});
      final staleTmp = await writeFile(
        'course_info.789.tmp',
        age: const Duration(hours: 2),
        body: '123456',
      );
      final freshTmp = await writeFile(
        'course_info.790.tmp',
        age: const Duration(minutes: 2),
        body: '123456',
      );
      final other = await writeFile(
        'keep.txt',
        age: const Duration(days: 10),
        body: 'keep',
      );

      final noticeFile = File('${tempDir.path}/cache/notice_list_v1.json');
      final size = await CacheStore.cacheSize();
      expect(size, noticeFile.lengthSync() + staleTmp.lengthSync());

      final deleted = await CacheStore.clearCache();
      expect(deleted, 2);
      expect(await CacheStore.cacheSize(), 0);
      expect(noticeFile.existsSync(), isFalse);
      expect(staleTmp.existsSync(), isFalse);
      expect(freshTmp.existsSync(), isTrue);
      expect(other.existsSync(), isTrue);
      expect(
        File('${tempDir.path}/cache/usst_appearance.json').existsSync(),
        isTrue,
      );
      expect(
        File('${tempDir.path}/cache/map.calibration.v1.json').existsSync(),
        isTrue,
      );

      // 内存里临时缓存已被清掉，长驻项仍可直接读到
      expect(await CacheStore.read('notice_list_v1'), isNull);
      expect(
        (await CacheStore.read('usst_appearance'))?.data,
        <String, dynamic>{'mode': 'dark'},
      );
    });
  });
}
