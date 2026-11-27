import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/http/cancel_token.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/course_repository.dart';
import 'package:project_usst/data/jwc/training_plan_repository.dart';
import 'package:project_usst/pages/academic_page.dart';
import 'package:project_usst/widgets/app_progress.dart';

class _FakePlanRepository extends TrainingPlanRepository {
  Completer<TrainingPlanOpenResult>? completer;

  @override
  Future<TrainingPlanOpenResult> resolveMyPlan({
    required String major,
    int? cohort,
    RequestCancelToken? cancelToken,
    void Function(String stage, double? progress)? onProgress,
  }) {
    onProgress?.call('正在拉取 2025级本科培养计划-下册.pdf', 0.45);
    completer = Completer<TrainingPlanOpenResult>();
    return completer!.future;
  }
}

void main() {
  const storageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final stored = <String, String>{};

  setUp(() async {
    stored.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, (call) async {
          final args =
              (call.arguments as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
          final key = args['key'] as String?;
          switch (call.method) {
            case 'read':
              return stored[key];
            case 'write':
              stored[key!] = args['value'] as String;
              return null;
            case 'delete':
              stored.remove(key);
              return null;
            case 'deleteAll':
              stored.clear();
              return null;
            case 'readAll':
              return Map<String, String>.from(stored);
            case 'containsKey':
              return stored.containsKey(key);
            default:
              return null;
          }
        });
    CacheStore.directoryOverride = () async =>
        throw const FileSystemException('测试环境不落盘');
    CacheStore.clearMemory();
    stored['usst_cas_session_v2'] = SessionStore.encode(
      StoredSession(
        cookies: const [],
        username: '2535060101',
        savedAt: DateTime(2026, 11, 18),
      ),
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, null);
    CacheStore.directoryOverride = null;
    CacheStore.clearMemory();
  });

  testWidgets('具体专业不展示完整上下册入口，点查看在卡片内展示进度与错误兜底查看网页', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await CourseRepository.save(
      CourseSnapshot(
        termLabel: '2025-2026-1',
        xnm: '2025',
        xqm: '3',
        courses: const [],
        updatedAt: DateTime(2026, 11, 18),
        majorName: '康复工程',
      ),
    );
    final repo = _FakePlanRepository();
    final auth = JwglAuth.forTesting(
      SessionStore(),
      recoveryTimeout: Duration.zero,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AcademicPage(planRepository: repo, auth: auth),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('康复工程'), findsOneWidget);
    expect(find.text('查看'), findsNothing);
    expect(find.text('查看完整培养计划（上、下册）'), findsNothing);

    // 点整行：卡片原地出现进度条与阶段提示、取消按钮
    await tester.tap(find.text('康复工程'));
    await tester.pump();
    expect(find.byType(AppProgressBar), findsOneWidget);
    expect(find.textContaining('2025级本科培养计划-下册.pdf'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);

    // 失败后显示错误与唯一的「重试」「查看网页」兜底
    repo.completer!.completeError(const TrainingPlanException('测试匹配失败'));
    await tester.pumpAndSettle();
    expect(find.text('测试匹配失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('查看网页'), findsOneWidget);
  });

  testWidgets('招生大类在培养计划卡片下方展示查看完整培养计划（上、下册）入口', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await CourseRepository.save(
      CourseSnapshot(
        termLabel: '2025-2026-1',
        xnm: '2025',
        xqm: '3',
        courses: const [],
        updatedAt: DateTime(2026, 11, 18),
        majorName: '工科试验班(电子与信息类)',
      ),
    );
    final repo = _FakePlanRepository();
    final auth = JwglAuth.forTesting(
      SessionStore(),
      recoveryTimeout: Duration.zero,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AcademicPage(planRepository: repo, auth: auth),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('工科试验班(电子与信息类)'), findsOneWidget);
    expect(find.text('查看完整培养计划（上、下册）'), findsOneWidget);
  });
}
