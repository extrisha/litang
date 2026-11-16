import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/attachment_cache.dart';

void main() {
  group('AttachmentCache.safeFilename', () {
    test('常规正常文件名保持不变', () {
      expect(AttachmentCache.safeFilename('homework.pdf'), 'homework.pdf');
      expect(AttachmentCache.safeFilename('实验报告_李华.docx'), '实验报告_李华.docx');
    });

    test('过滤非法文件系统字符', () {
      expect(
        AttachmentCache.safeFilename('report/2026:01*test?.pdf'),
        'report_2026_01_test_.pdf',
      );
      expect(
        AttachmentCache.safeFilename(r'path\to<file>|"pipe".doc'),
        'path_to_file___pipe_.doc',
      );
    });

    test('防止路径遍历（.. 和多点攻击）', () {
      expect(
        AttachmentCache.safeFilename('../../etc/passwd'),
        '____etc_passwd',
      );
      expect(AttachmentCache.safeFilename('..'), startsWith('attachment_'));
      expect(AttachmentCache.safeFilename('.'), startsWith('attachment_'));
      expect(AttachmentCache.safeFilename(''), startsWith('attachment_'));
      expect(AttachmentCache.safeFilename('....'), startsWith('attachment_'));
    });
  });

  group('AttachmentCache.trim', () {
    late Directory root;
    late Directory downloads;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('litang_attachment_test');
      downloads = Directory('${root.path}/downloads')
        ..createSync(recursive: true);
      AttachmentCache.directoryOverride = () async => root;
    });

    tearDown(() async {
      AttachmentCache.directoryOverride = null;
      if (await root.exists()) await root.delete(recursive: true);
    });

    Future<File> make(
      String name, {
      required Duration age,
      int bytes = 16,
    }) async {
      final dir = Directory('${downloads.path}/key1')
        ..createSync(recursive: true);
      final file = File('${dir.path}/$name')
        ..writeAsBytesSync(List<int>.filled(bytes, 0x41));
      await file.setLastModified(DateTime.now().subtract(age));
      return file;
    }

    test('超过 maxAge 的附件删掉，新的留下', () async {
      final stale = await make('old.pdf', age: const Duration(days: 30));
      final fresh = await make('new.pdf', age: const Duration(days: 1));

      final deleted = await AttachmentCache.trim();
      expect(deleted, 1);
      expect(stale.existsSync(), isFalse);
      expect(fresh.existsSync(), isTrue);
    });

    test('总量超过 maxBytes 时按最久未用的顺序删', () async {
      final old = await make(
        'a.pdf',
        age: const Duration(days: 5),
        bytes: 1024,
      );
      final young = await make(
        'b.pdf',
        age: const Duration(days: 1),
        bytes: 1024,
      );

      // 限额只够一份：最旧的先走
      final deleted = await AttachmentCache.trim(maxBytes: 1024);
      expect(deleted, 1);
      expect(old.existsSync(), isFalse);
      expect(young.existsSync(), isTrue);
    });

    test('下载中断的 .part 会被清掉', () async {
      final part = await make('x.pdf.part', age: const Duration(days: 2));
      await AttachmentCache.trim();
      expect(part.existsSync(), isFalse);
    });
  });
}
