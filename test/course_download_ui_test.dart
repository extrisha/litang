import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/download_prefs.dart';
import 'package:project_usst/widgets/course_download_ui.dart';

void main() {
  group('DownloadPrefs 持久化', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('download_prefs_test');
      CacheStore.directoryOverride = () async => temp;
      CacheStore.clearMemory();
      DownloadPrefs.instance.debugReset();
    });

    tearDown(() async {
      CacheStore.directoryOverride = null;
      CacheStore.clearMemory();
      DownloadPrefs.instance.debugReset();
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });

    test('保存下载位置后，clearCache 与 enforceRetention 不清除配置', () async {
      await DownloadPrefs.instance.setDestination(
        DownloadDestination.systemDownloads,
      );
      final file = File('${temp.path}/cache/${DownloadPrefs.storageKey}.json');
      expect(file.existsSync(), isTrue);
      await file.setLastModified(
        DateTime.now().subtract(const Duration(days: 60)),
      );

      await CacheStore.clearCache();
      await CacheStore.enforceRetention();
      CacheStore.clearMemory();
      DownloadPrefs.instance.debugReset();

      await DownloadPrefs.instance.ensureLoaded();
      expect(
        DownloadPrefs.instance.destination.value,
        DownloadDestination.systemDownloads,
      );
    });
  });

  group('多文件选择与下载位置弹层', () {
    testWidgets('showMultiFilePickerSheet 支持全选与单个文件取消勾选', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      Set<String>? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    picked = await showMultiFilePickerSheet(
                      context,
                      title: '第1章',
                      items: const <CourseDownloadItem>[
                        CourseDownloadItem(
                          id: '1',
                          name: '讲义.pdf',
                          size: 1024,
                          typeLabel: 'PDF',
                        ),
                        CourseDownloadItem(
                          id: '2',
                          name: '习题.docx',
                          size: 2048,
                          typeLabel: 'DOC',
                        ),
                      ],
                      initialSelectedIds: const <String>{},
                    );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      // 默认全选
      expect(find.text('确定（已选 2 项）'), findsOneWidget);

      // 取消勾选第一个文件
      await tester.tap(find.text('讲义.pdf'));
      await tester.pump();
      expect(find.text('确定（已选 1 项）'), findsOneWidget);

      // 点确定返回剩余项
      await tester.tap(find.text('确定（已选 1 项）'));
      await tester.pumpAndSettle();
      expect(picked, <String>{'2'});
    });

    testWidgets('showDownloadDestinationSheet 返回用户选中的位置', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      DownloadDestination? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    picked = await showDownloadDestinationSheet(context);
                  },
                  child: const Text('选位置'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('选位置'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(DownloadDestination.systemDownloads.title));
      await tester.pump();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(picked, DownloadDestination.systemDownloads);
    });
  });
}
