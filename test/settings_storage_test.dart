import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/attachment_cache.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/download_prefs.dart';
import 'package:project_usst/data/jwc/training_plan_repository.dart';
import 'package:project_usst/pages/settings_page.dart';
import 'package:project_usst/services/update_service.dart';

void main() {
  group('TrainingPlanRepository / UpdateService 缓存清理', () {
    late Directory docDir;
    late Directory tmpDir;

    setUp(() async {
      docDir = await Directory.systemTemp.createTemp('litang_plan_cache');
      tmpDir = await Directory.systemTemp.createTemp('litang_apk_cache');
      TrainingPlanRepository.directoryOverride = () async => docDir;
      UpdateService.tempDirectoryOverride = () async => tmpDir;
    });

    tearDown(() async {
      TrainingPlanRepository.directoryOverride = null;
      UpdateService.tempDirectoryOverride = null;
      for (final dir in <Directory>[docDir, tmpDir]) {
        if (await dir.exists()) {
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
        }
      }
    });

    test('TrainingPlanRepository 只统计并清理 PDF 与过期 .part', () async {
      final folder = Directory('${docDir.path}/training-plans')
        ..createSync(recursive: true);
      final pdf = File('${folder.path}/plan.pdf')
        ..writeAsStringSync('%PDF-1.4\ncontent');
      final stalePart = File('${folder.path}/old.pdf.part')
        ..writeAsStringSync('partial-old');
      await stalePart.setLastModified(
        DateTime.now().subtract(const Duration(hours: 2)),
      );
      final freshPart = File('${folder.path}/active.pdf.part')
        ..writeAsStringSync('partial-active');
      final unrelated = File('${folder.path}/note.txt')
        ..writeAsStringSync('ignore');

      expect(
        await TrainingPlanRepository.cacheSize(),
        pdf.lengthSync() + stalePart.lengthSync(),
      );

      final deleted = await TrainingPlanRepository.clearCache();
      expect(deleted, 2);
      expect(pdf.existsSync(), isFalse);
      expect(stalePart.existsSync(), isFalse);
      expect(freshPart.existsSync(), isTrue);
      expect(unrelated.existsSync(), isTrue);
      expect(await TrainingPlanRepository.cacheSize(), 0);
    });

    test('UpdateService 只统计并清理残留安装包', () async {
      final apk = File('${tmpDir.path}/litang-1.0.0.apk')
        ..writeAsStringSync('apk-bytes');
      final other = File('${tmpDir.path}/other.tmp')..writeAsStringSync('keep');

      expect(await UpdateService.cachedApkSize(), apk.lengthSync());
      expect(await UpdateService.clearCachedApks(), 1);
      expect(apk.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
      expect(await UpdateService.cachedApkSize(), 0);
    });
  });

  group('SettingsPage 清理下载与清理缓存互不干扰', () {
    late Directory root;
    late Directory tmpDir;

    setUp(() async {
      PackageInfo.setMockInitialValues(
        appName: '理堂',
        packageName: 'com.example.project_usst',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
      root = await Directory.systemTemp.createTemp('litang_settings_storage');
      tmpDir = await Directory.systemTemp.createTemp('litang_settings_tmp');
      AttachmentCache.directoryOverride = () async => root;
      CacheStore.directoryOverride = () async => root;
      TrainingPlanRepository.directoryOverride = () async => root;
      UpdateService.tempDirectoryOverride = () async => tmpDir;
      CacheStore.clearMemory();
    });

    tearDown(() async {
      exportToSystemDownloadsOverride = null;
      AttachmentCache.sizeNotifier.value = 0;
      AttachmentCache.directoryOverride = null;
      CacheStore.directoryOverride = null;
      TrainingPlanRepository.directoryOverride = null;
      UpdateService.tempDirectoryOverride = null;
      CacheStore.clearMemory();
      for (final dir in <Directory>[root, tmpDir]) {
        if (await dir.exists()) {
          try {
            await dir.delete(recursive: true);
          } catch (_) {}
        }
      }
    });

    Future<void> waitUntilFound(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 40; i++) {
        await tester.pump();
        if (finder.evaluate().isNotEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
    }

    testWidgets('分别确认后只清理各自目标文件并保留长驻配置', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      late File downloadFile;
      late File ephemeralFile;
      late File durableFile;
      late File planPdf;
      late File apkFile;

      await tester.runAsync(() async {
        final downloadsDir = Directory('${root.path}/downloads')
          ..createSync(recursive: true);
        downloadFile = File('${downloadsDir.path}/hw.pdf')
          ..writeAsBytesSync(List<int>.filled(2048, 1));
        await AttachmentCache.refreshSize();

        await CacheStore.write('notice_list_v1', <String>['item']);
        ephemeralFile = File('${root.path}/cache/notice_list_v1.json');

        await CacheStore.write('usst_appearance', <String, String>{
          'mode': 'dark',
        });
        durableFile = File('${root.path}/cache/usst_appearance.json');

        final plansDir = Directory('${root.path}/training-plans')
          ..createSync(recursive: true);
        planPdf = File('${plansDir.path}/2025.pdf')
          ..writeAsBytesSync(List<int>.filled(1024, 2));

        apkFile = File('${tmpDir.path}/litang-2.0.0.apk')
          ..writeAsBytesSync(List<int>.filled(512, 3));
      });

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const SettingsPage()),
      );
      await tester.scrollUntilVisible(
        find.text('清理下载'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await waitUntilFound(tester, find.textContaining('临时缓存：'));
      await tester.pumpAndSettle();

      expect(find.text('清理下载'), findsOneWidget);
      expect(find.text('已下载附件：2 KB'), findsOneWidget);
      expect(find.text('清理缓存'), findsOneWidget);
      expect(find.textContaining('临时缓存：'), findsOneWidget);
      expect(find.text('临时缓存：暂无缓存'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(TextButton),
        ),
        findsNothing,
      );

      // 1. 先点「清理下载」并确认：只清 downloads/，缓存与长驻项都在
      await tester.tap(find.text('清理下载'));
      await tester.pumpAndSettle();
      expect(find.text('清理下载文件？'), findsOneWidget);

      await tester.tap(find.text('清理').last);
      await waitUntilFound(tester, find.text('已下载附件：暂无文件'));
      await tester.pumpAndSettle();

      expect(downloadFile.existsSync(), isFalse);
      expect(find.text('已下载附件：暂无文件'), findsOneWidget);
      expect(ephemeralFile.existsSync(), isTrue);
      expect(planPdf.existsSync(), isTrue);
      expect(apkFile.existsSync(), isTrue);
      expect(durableFile.existsSync(), isTrue);

      // 2. 再点「清理缓存」并确认：清临时缓存 + 培养计划 PDF + 安装包，保留长驻配置
      await tester.tap(find.text('清理缓存'));
      await tester.pumpAndSettle();
      expect(find.text('清理缓存？'), findsOneWidget);

      await tester.tap(find.text('清理').last);
      await waitUntilFound(tester, find.text('临时缓存：暂无缓存'));
      await tester.pumpAndSettle();

      expect(ephemeralFile.existsSync(), isFalse);
      expect(planPdf.existsSync(), isFalse);
      expect(apkFile.existsSync(), isFalse);
      expect(durableFile.existsSync(), isTrue);
      expect(find.text('临时缓存：暂无缓存'), findsOneWidget);
    });

    test('AttachmentCache.listFiles 与 deleteFiles 跳过 .part 并清理空目录', () async {
      final dirA = Directory('${root.path}/downloads/hash_a')
        ..createSync(recursive: true);
      final dirB = Directory('${root.path}/downloads/hash_b')
        ..createSync(recursive: true);
      final fileA = File('${dirA.path}/a.pdf')
        ..writeAsBytesSync(List<int>.filled(600, 1));
      final fileB = File('${dirB.path}/b.pdf')
        ..writeAsBytesSync(List<int>.filled(400, 2));
      final partFile = File('${dirB.path}/b.pdf.part')
        ..writeAsBytesSync(List<int>.filled(100, 3));

      final listed = await AttachmentCache.listFiles();
      final paths = listed.map((f) => f.path.replaceAll('\\', '/')).toSet();
      expect(
        paths,
        equals(<String>{
          fileA.path.replaceAll('\\', '/'),
          fileB.path.replaceAll('\\', '/'),
        }),
      );

      await AttachmentCache.deleteFiles(<File>[fileA]);
      expect(fileA.existsSync(), isFalse);
      expect(dirA.existsSync(), isFalse);
      expect(fileB.existsSync(), isTrue);
      expect(partFile.existsSync(), isTrue);
      expect(AttachmentCache.sizeNotifier.value, 400);
    });

    testWidgets('转移下载文件：部分失败保留未成功项，全部成功后清零', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      late File doc1;
      late File doc2;

      await tester.runAsync(() async {
        final dirA = Directory('${root.path}/downloads/a')
          ..createSync(recursive: true);
        final dirB = Directory('${root.path}/downloads/b')
          ..createSync(recursive: true);
        doc1 = File('${dirA.path}/doc1.pdf')
          ..writeAsBytesSync(List<int>.filled(1024, 1));
        doc2 = File('${dirB.path}/doc2.pdf')
          ..writeAsBytesSync(List<int>.filled(2048, 2));
        await AttachmentCache.refreshSize();
      });

      exportToSystemDownloadsOverride =
          ({
            required String sourcePath,
            String? courseName,
            required String fileName,
          }) async {
            return fileName == 'doc1.pdf';
          };

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const SettingsPage()),
      );
      await tester.scrollUntilVisible(
        find.text('转移下载文件'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await waitUntilFound(tester, find.text('移至系统 Download/理堂/（3 KB）'));
      await tester.pumpAndSettle();

      // 1. 部分失败：doc1 成功、doc2 失败
      await tester.tap(find.text('转移下载文件'));
      await tester.pumpAndSettle();
      expect(find.text('转移下载文件？'), findsOneWidget);

      await tester.tap(find.text('转移').last);
      await waitUntilFound(tester, find.text('已转移 1 个文件，1 个失败（已保留在缓存）'));
      await tester.pumpAndSettle();

      expect(doc1.existsSync(), isFalse);
      expect(doc2.existsSync(), isTrue);
      expect(AttachmentCache.sizeNotifier.value, 2048);

      // 2. 全部成功：继续转移剩余 doc2
      exportToSystemDownloadsOverride = ({
        required String sourcePath,
        String? courseName,
        required String fileName,
      }) async => true;

      await tester.tap(find.text('转移下载文件'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('转移').last);
      await waitUntilFound(tester, find.text('已转移 1 个文件到系统下载目录'));
      await tester.pumpAndSettle();

      expect(doc2.existsSync(), isFalse);
      expect(AttachmentCache.sizeNotifier.value, 0);
      expect(find.text('暂无可转移的下载文件'), findsOneWidget);
      expect(find.text('已下载附件：暂无文件'), findsOneWidget);
    });
  });
}
