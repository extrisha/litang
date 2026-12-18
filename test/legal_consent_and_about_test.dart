import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/legal_consent.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/pages/about_page.dart';
import 'package:project_usst/pages/map/widgets/map_hud.dart';
import 'package:project_usst/widgets/legal_documents.dart';

void main() {
  test('隐私声明说明扩展权限，免责声明明确第三方与自定义扩展责任', () {
    final privacy = kPrivacyPolicyDoc.sections
        .expand((section) => section.paragraphs)
        .join();
    expect(privacy, isNot(contains('公钥验签')));
    expect(privacy, contains('默认关闭'));
    for (final permission in [
      'auth:sso',
      'web:auth',
      'net:fetch',
      'location',
    ]) {
      expect(privacy, contains(permission));
    }

    final clause = kDisclaimerDoc.sections.singleWhere(
      (section) => section.title == '五、第三方与自定义扩展免责',
    );
    final text = clause.paragraphs.join();
    expect(text, contains('不内置开发者签名背书机制'));
    expect(text, contains('扩展作者与使用者自行承担全部责任'));
    expect(text, contains('不对这些扩展作审查、担保或背书'));
  });

  group('LegalConsent 持久化与缓存隔离', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('legal_consent_test_');
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
      LegalConsent.instance.debugReset();
    });

    tearDown(() {
      LegalConsent.instance.debugReset();
      CacheStore.clearMemory();
      CacheStore.directoryOverride = null;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('首次加载为未同意，accept 后持久化且不受 clearCache 影响', () async {
      await LegalConsent.instance.ensureLoaded();
      expect(LegalConsent.instance.isLoaded, isTrue);
      expect(LegalConsent.instance.accepted.value, isFalse);
      expect(LegalConsent.instance.shouldPrompt, isTrue);

      await LegalConsent.instance.accept();
      expect(LegalConsent.instance.accepted.value, isTrue);
      expect(LegalConsent.instance.shouldPrompt, isFalse);

      // 写入一条临时缓存后执行清理，确保同意状态不被清掉
      await CacheStore.write('ephemeral_probe_v1', <String, dynamic>{'x': 1});
      await CacheStore.clearCache();

      LegalConsent.instance.debugReset();
      await LegalConsent.instance.ensureLoaded();
      expect(LegalConsent.instance.accepted.value, isTrue);
      expect(LegalConsent.instance.shouldPrompt, isFalse);
    });
  });

  group('首次启动声明弹窗与 RootScaffold 拦截', () {
    tearDown(() {
      LegalConsent.instance.debugReset();
    });

    testWidgets('showFirstLaunchConsentDialog 支持查看全文、拒绝回调与同意返回', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);

      var declined = false;
      bool? result;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showFirstLaunchConsentDialog(
                    context,
                    onDecline: () => declined = true,
                  );
                },
                child: const Text('打开弹窗'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('使用须知与隐私声明'), findsOneWidget);
      expect(find.text('不同意并退出'), findsOneWidget);
      expect(find.text('同意并继续'), findsOneWidget);

      await tester.tap(find.text('不同意并退出'));
      await tester.pump();
      expect(declined, isTrue);
      expect(find.text('使用须知与隐私声明'), findsOneWidget);

      // 点开《隐私声明》完整弹层
      await tester.tap(find.text('《隐私声明》'));
      await tester.pumpAndSettle();
      expect(find.text('隐私声明'), findsOneWidget);
      expect(find.text('一、项目定位与无业务服务器原则'), findsOneWidget);

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('RootScaffold 在首次未同意时自动弹出使用须知弹窗并可同意持久化', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('root_consent_test_');
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
      LegalConsent.instance.debugReset(loaded: true, accepted: false);
      addTearDown(() {
        LegalConsent.instance.debugReset();
        CacheStore.clearMemory();
        CacheStore.directoryOverride = null;
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          navigatorKey: appNavigatorKey,
          home: const RootScaffold(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('使用须知与隐私声明'), findsOneWidget);
      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();

      expect(find.text('使用须知与隐私声明'), findsNothing);
      expect(LegalConsent.instance.accepted.value, isTrue);
      expect(LegalConsent.instance.shouldPrompt, isFalse);

      // 推进 21 秒以清理 RootScaffold.initState 里 JwglAuth.restore() 的超时定时器
      await tester.pump(const Duration(seconds: 21));
    });
  });

  group('AboutPage 与地图版权说明', () {
    testWidgets('AboutPage 去除仓库链接并保留邮箱与隐私/免责声明入口', (tester) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const AboutPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('GitHub 仓库'), findsNothing);
      expect(find.text('Gitee 仓库'), findsNothing);
      expect(find.text(kLegalContactEmail), findsOneWidget);
      expect(find.text('隐私声明'), findsOneWidget);
      expect(find.text('免责声明与使用须知'), findsOneWidget);
      expect(find.text('开源协议与第三方许可'), findsOneWidget);

      await tester.tap(find.text('免责声明与使用须知'));
      await tester.pumpAndSettle();
      expect(find.text('一、非官方与学习用途声明'), findsOneWidget);
      expect(find.text('二、数据来源与准确性说明'), findsOneWidget);

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('一、非官方与学习用途声明'), findsNothing);
    });

    testWidgets('MapAttributionBadge 展示官方来源与侵删并在点击后弹出完整说明', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: MapAttributionBadge(
                  onTap: () => showMapAttributionDialog(context),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('底图来源：上海理工大学官方资料 · 侵删'), findsOneWidget);
      await tester.tap(find.byType(MapAttributionBadge));
      await tester.pumpAndSettle();

      expect(find.text('地图数据与版权说明'), findsOneWidget);
      expect(find.textContaining('上海理工大学官方公开资料'), findsOneWidget);
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);
      expect(find.textContaining(kLegalContactEmail), findsOneWidget);
    });
  });
}
