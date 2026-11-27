import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/services/update_service.dart';
import 'package:project_usst/widgets/attachment_opener.dart';

void main() {
  group('UpdateInfo.fromJson', () {
    Map<String, dynamic> base() => <String, dynamic>{
      'version': '0.4.1',
      'versionCode': 15,
      'notes': '修了几个 bug',
      'apk_github': 'https://example.com/a.apk',
      'apk_gitee': 'https://example.com/g.apk',
      'sha256': 'ABCDEF',
    };

    test('没有 minVersionCode 时默认不强制', () {
      final info = UpdateInfo.fromJson(base())!;
      expect(info.version, '0.4.1');
      expect(info.versionCode, 15);
      expect(info.minVersionCode, 0);
      expect(info.mandatory, isFalse);
      expect(info.sha256, 'abcdef'); // 统一小写
    });

    test('带 minVersionCode 时能读出来', () {
      final json = base()..['minVersionCode'] = 16;
      expect(UpdateInfo.fromJson(json)!.minVersionCode, 16);
    });

    test('version / versionCode 缺失或非法时返回 null', () {
      expect(UpdateInfo.fromJson(<String, dynamic>{}), isNull);
      expect(
        UpdateInfo.fromJson(<String, dynamic>{'version': '0.4.1'}),
        isNull,
      );
      expect(UpdateInfo.fromJson(<String, dynamic>{'versionCode': 15}), isNull);
    });
  });

  group('是否强制更新', () {
    test('低于云端最低版本必须更新', () {
      expect(UpdateService.isMandatory(current: 14, min: 15), isTrue);
      expect(UpdateService.isMandatory(current: 15, min: 15), isFalse);
      expect(UpdateService.isMandatory(current: 16, min: 15), isFalse);
    });

    test('min 为 0 或负数一律不强制（默认行为）', () {
      expect(UpdateService.isMandatory(current: 1, min: 0), isFalse);
      expect(UpdateService.isMandatory(current: 1, min: -5), isFalse);
    });

    test('withMandatory 只改标志位，其它字段不变', () {
      final info = UpdateInfo.fromJson(<String, dynamic>{
        'version': '0.4.1',
        'versionCode': 15,
        'notes': 'n',
        'apk_github': 'g',
        'apk_gitee': 't',
        'sha256': 'x',
        'minVersionCode': 15,
      })!;
      final forced = info.withMandatory(true);
      expect(forced.mandatory, isTrue);
      expect(forced.version, info.version);
      expect(forced.versionCode, info.versionCode);
      expect(forced.minVersionCode, 15);
      expect(info.withMandatory(false).mandatory, isFalse);
    });
  });

  group('下载地址候选', () {
    UpdateInfo info(String gitee) => UpdateInfo(
      version: '0.4.2',
      versionCode: 16,
      notes: '',
      githubUrl:
          'https://github.com/o/r/releases/latest/download/app-release.apk',
      giteeUrl: gitee,
      sha256: 'x',
    );

    test('Gitee 优先，然后是它的 v 前缀备选，最后才是 GitHub', () {
      final urls = UpdateService.candidateUrls(
        info('https://gitee.com/o/r/releases/download/0.4.2/app-release.apk'),
      );
      expect(urls.length, 3);
      expect(urls[0], contains('gitee.com'));
      expect(urls[0], contains('/download/0.4.2/'));
      expect(urls[1], contains('/download/v0.4.2/'));
      expect(urls[2], contains('latest/download'));
    });

    test('Gitee tag 带 v 时，反过来补一个不带 v 的', () {
      final urls = UpdateService.candidateUrls(
        info('https://gitee.com/o/r/releases/download/v0.4.2/app-release.apk'),
      );
      expect(urls.length, 3);
      expect(urls[0], contains('/download/v0.4.2/'));
      expect(urls[1], contains('/download/0.4.2/'));
      expect(urls[1], isNot(contains('v0.4.2')));
    });

    test('没有 download 段的地址不会凭空造备选', () {
      final urls = UpdateService.candidateUrls(
        info('https://example.com/a.apk'),
      );
      expect(urls.length, 2);
    });

    test('空地址只留下有值的那些', () {
      final urls = UpdateService.candidateUrls(
        const UpdateInfo(
          version: '1',
          versionCode: 1,
          notes: '',
          githubUrl: '',
          giteeUrl: 'https://gitee.com/o/r/releases/download/1.0/a.apk',
          sha256: '',
        ),
      );
      expect(urls.first, contains('gitee.com'));
      expect(urls.every((u) => u.isNotEmpty), isTrue);
    });
  });

  group('Windows 更新解析与缓存清理', () {
    Map<String, dynamic> manifestWithWin() => <String, dynamic>{
      'version': '0.8.6',
      'versionCode': 100,
      'notes': '通用说明',
      'apk_github': 'https://example.com/app.apk',
      'apk_gitee': 'https://dl.example.com/app.apk',
      'sha256': 'apksha',
      'windows': <String, dynamic>{
        'version': '0.8.7',
        'versionCode': 101,
        'minVersionCode': 101,
        'notes': '桌面端更新说明',
        'setup_github': 'https://github.com/o/r/setup.exe',
        'setup_cdn': 'https://dl.example.com/setup.exe',
        'setup_sha256': 'SETUPSHA',
        'portable_github': 'https://github.com/o/r/portable.zip',
        'portable_cdn': 'https://dl.example.com/portable.zip',
        'portable_sha256': 'PORTABLESHA',
      },
    };

    test('Windows 无 windows 字段时返回 null', () {
      expect(
        UpdateInfo.fromJson(<String, dynamic>{
          'version': '0.8.6',
          'versionCode': 100,
          'apk_github': 'https://example.com/a.apk',
          'sha256': 'abc',
        }, platform: TargetPlatform.windows),
        isNull,
      );
    });

    test('Windows 安装版命中 setup 包，便携版命中 portable 包', () {
      final setup = UpdateInfo.fromJson(
        manifestWithWin(),
        platform: TargetPlatform.windows,
        windowsInstalled: true,
      )!;
      expect(setup.packageKind, UpdatePackageKind.windowsSetup);
      expect(setup.version, '0.8.7');
      expect(setup.versionCode, 101);
      expect(setup.minVersionCode, 101);
      expect(setup.notes, '桌面端更新说明');
      expect(setup.giteeUrl, 'https://dl.example.com/setup.exe');
      expect(setup.sha256, 'setupsha');

      final portable = UpdateInfo.fromJson(
        manifestWithWin(),
        platform: TargetPlatform.windows,
        windowsInstalled: false,
      )!;
      expect(portable.packageKind, UpdatePackageKind.windowsPortable);
      expect(portable.giteeUrl, 'https://dl.example.com/portable.zip');
      expect(portable.sha256, 'portablesha');
    });

    test('cachedApkSize 与 clearCachedApks 同时覆盖 apk / exe / zip', () async {
      final temp = await Directory.systemTemp.createTemp('litang-update-test-');
      UpdateService.tempDirectoryOverride = () async => temp;
      addTearDown(() async {
        UpdateService.tempDirectoryOverride = null;
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      await File('${temp.path}${Platform.pathSeparator}litang-0.8.6.apk')
          .writeAsBytes(List<int>.filled(10, 1));
      await File('${temp.path}${Platform.pathSeparator}litang-0.8.7-setup.exe')
          .writeAsBytes(List<int>.filled(20, 2));
      await File(
        '${temp.path}${Platform.pathSeparator}litang-0.8.7-portable.zip',
      ).writeAsBytes(List<int>.filled(30, 3));
      await File('${temp.path}${Platform.pathSeparator}other.tmp')
          .writeAsBytes(List<int>.filled(40, 4));

      expect(await UpdateService.cachedApkSize(), 60);
      expect(await UpdateService.clearCachedApks(), 3);
      expect(await UpdateService.cachedApkSize(), 0);
      expect(
        File('${temp.path}${Platform.pathSeparator}other.tmp').existsSync(),
        isTrue,
      );
    });

    test('windowsSetupArgs 与 formatWindowsArgs 正确携带并转义安装目录', () {
      UpdateService.windowsExecutablePathOverride =
          r'C:\Program Files\LiTang\litang.exe';
      addTearDown(() => UpdateService.windowsExecutablePathOverride = null);

      final dir = UpdateService.currentWindowsInstallDir();
      expect(dir, r'C:\Program Files\LiTang');

      final args = UpdateService.windowsSetupArgs(installDir: dir);
      expect(args, <String>[
        '/SILENT',
        '/CLOSEAPPLICATIONS',
        '/RESTARTAPPLICATIONS',
        r'/DIR=C:\Program Files\LiTang',
      ]);
      expect(
        UpdateService.formatWindowsArgs(args),
        r'/SILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS "/DIR=C:\Program Files\LiTang"',
      );
    });

    test('UpdateService.install 在 UAC 授权成功时退出，取消时抛错且不退出', () async {
      UpdateService.windowsExecutablePathOverride =
          r'C:\Users\demo\AppData\Local\Programs\LiTang\litang.exe';
      var exitedCode = -1;
      UpdateService.exitOverride = (code) => exitedCode = code;
      String? launchedPath;
      String? launchedArgs;
      UpdateService.elevatedLauncherOverride = (path, args) async {
        launchedPath = path;
        launchedArgs = args;
        return 'ok';
      };
      addTearDown(() {
        UpdateService.windowsExecutablePathOverride = null;
        UpdateService.exitOverride = null;
        UpdateService.elevatedLauncherOverride = null;
      });

      await UpdateService.install(
        r'C:\temp\litang-0.8.7-setup.exe',
        kind: UpdatePackageKind.windowsSetup,
      );
      expect(launchedPath, r'C:\temp\litang-0.8.7-setup.exe');
      expect(
        launchedArgs,
        contains(r'/DIR=C:\Users\demo\AppData\Local\Programs\LiTang'),
      );
      expect(exitedCode, 0);

      exitedCode = -1;
      UpdateService.elevatedLauncherOverride = (path, args) async =>
          'cancelled';
      await expectLater(
        () => UpdateService.install(
          r'C:\temp\litang-0.8.7-setup.exe',
          kind: UpdatePackageKind.windowsSetup,
        ),
        throwsException,
      );
      expect(exitedCode, -1);
    });

    test('AttachmentPreview.useSystemOpener 仅在 Windows 端启用', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(AttachmentPreview.useSystemOpener, isTrue);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(AttachmentPreview.useSystemOpener, isFalse);
    });

    test('Windows 便携版使用单参数 /select,<path> 拉起资源管理器', () async {
      String? exe;
      List<String>? args;
      UpdateService.processStarterOverride = (executable, arguments) async {
        exe = executable;
        args = arguments;
      };
      addTearDown(() => UpdateService.processStarterOverride = null);

      const zipPath = r'C:\temp\My App\litang-0.8.7-portable.zip';
      await UpdateService.install(
        zipPath,
        kind: UpdatePackageKind.windowsPortable,
      );
      expect(exe, 'explorer.exe');
      expect(args, <String>[
        r'/select,C:\temp\My App\litang-0.8.7-portable.zip',
      ]);
    });

    test('UpdateService.download 取消时抛出 UpdateCancelledException', () async {
      final token = CancelToken()..cancel('user');
      await expectLater(
        () => UpdateService.download(
          const UpdateInfo(
            version: '0.8.7',
            versionCode: 101,
            notes: '',
            githubUrl: 'https://example.com/a.zip',
            giteeUrl: 'https://example.com/b.zip',
            sha256: 'abc',
          ),
          cancelToken: token,
        ),
        throwsA(isA<UpdateCancelledException>()),
      );
    });
  });
}
