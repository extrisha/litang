import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/lms/rollcall_model.dart';
import 'package:project_usst/data/sign/sign_target.dart';
import 'package:project_usst/pages/life/widgets/rollcall_card.dart';
import 'package:project_usst/widgets/app_spinner.dart';

/// 签到这一层原来有三份"类型 → 文案"的映射：`Rollcall` 上的四个判定、
/// 页面里的 `_signLabel`、学习通那张卡固定写 '去签到'。现在只有
/// [SignKind] / [SignTarget] 一份。这组用例同时钉住：
///  1) 类型判定顺序（自主签到优先于口令/雷达/二维码）；
///  2) 按钮文案与"能不能点"；
///  3) 卡片只认 [SignTarget]，不再认识两个后端模型。
Rollcall rollcall({
  String status = 'on_call',
  String type = 'number',
  bool isNumber = false,
  bool isRadar = false,
  bool isSelf = false,
  bool expired = false,
  String timeText = '',
}) => Rollcall(
  id: '1',
  courseName: '高等数学',
  status: status,
  type: type,
  isNumber: isNumber,
  isRadar: isRadar,
  isSelfRegistration: isSelf,
  isExpired: expired,
  timeText: timeText,
);

ChaoxingActivity activity({String otherId = ''}) => ChaoxingActivity(
  id: 'a1',
  courseName: '大学物理',
  name: '第一次签到',
  activeType: 'sign',
  status: 1,
  signCode: '1',
  courseId: 'c1',
  classId: 'k1',
  otherId: otherId,
  url: 'https://mobilelearn.chaoxing.com/widget/sign/e?id=1',
);

Widget host(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

RollcallCard card({
  List<SignTarget> targets = const <SignTarget>[],
  String? error,
  bool refreshing = false,
  VoidCallback? onRetry,
  ValueChanged<SignTarget>? onSign,
}) {
  return RollcallCard(
    targets: targets,
    error: error,
    refreshing: refreshing,
    onRetry: onRetry ?? () {},
    onSign: onSign ?? (_) {},
  );
}

void main() {
  group('类型判定', () {
    test('口令 / 雷达 / 二维码 / 自主签到各自的 kind', () {
      expect(SignTarget.fromRollcall(rollcall()).kind, SignKind.number);
      expect(
        SignTarget.fromRollcall(rollcall(type: 'radar')).kind,
        SignKind.radar,
      );
      expect(SignTarget.fromRollcall(rollcall(type: 'qr')).kind, SignKind.qr);
      expect(
        SignTarget.fromRollcall(rollcall(isSelf: true)).kind,
        SignKind.selfRegistration,
      );
      // 认不出来 → 让用户自己选（页面弹层）
      expect(
        SignTarget.fromRollcall(rollcall(type: 'whatever')).kind,
        SignKind.unknown,
      );
    });

    test('自主签到优先于其它类型（服务端会同时带 number/self 标记）', () {
      final target = SignTarget.fromRollcall(
        rollcall(type: 'number_self', isNumber: true, isSelf: true),
      );
      expect(target.kind, SignKind.selfRegistration);
    });

    test('学习通签到按 otherId 区分扫码与拍照/直达通道', () {
      final qr = SignTarget.fromActivity(activity(otherId: '2'));
      expect(qr.kind, SignKind.qr);
      expect(qr.actionLabel, '扫码签到');
      expect(qr.source, SignSource.chaoxing);
      expect(qr.sourceLabel, '学习通');

      final photo = SignTarget.fromActivity(activity(otherId: '0'));
      expect(photo.kind, SignKind.photo);
      expect(photo.actionLabel, '去签到');

      final code = SignTarget.fromActivity(activity(otherId: '5'));
      expect(code.kind, SignKind.number);
      expect(code.actionLabel, '输入口令');

      final location = SignTarget.fromActivity(activity(otherId: '4'));
      expect(location.kind, SignKind.photo);

      final legacy = SignTarget.fromActivity(activity());
      expect(legacy.kind, SignKind.unknown);
    });
  });

  group('按钮文案与可点状态', () {
    test('未签到时用类型文案，已签/已结束改写且不可点', () {
      final open = SignTarget.fromRollcall(rollcall());
      expect(open.canSign, isTrue);
      expect(open.actionLabel, '输入口令');

      final signed = SignTarget.fromRollcall(rollcall(status: 'signed'));
      expect(signed.canSign, isFalse);
      expect(signed.actionLabel, '已签到');

      final expired = SignTarget.fromRollcall(rollcall(expired: true));
      expect(expired.canSign, isFalse);
      expect(expired.actionLabel, '已结束');
    });

    test('副标题拼好类型与时间，页面不用再各自拼', () {
      final target = SignTarget.fromRollcall(
        rollcall(type: 'number', timeText: '08:00-08:10'),
      );
      expect(target.detail, '数字口令 · 08:00-08:10');
    });
  });

  group('卡片', () {
    testWidgets('不再自带刷新按钮：刷新统一交给页面下拉', (tester) async {
      await tester.pumpWidget(host(card()));
      await tester.pumpAndSettle();

      expect(find.byIcon(PhosphorIconsRegular.arrowClockwise), findsNothing);
      expect(find.text('暂无进行中的签到'), findsOneWidget);
    });

    testWidgets('下拉刷新期间显示统一的菊花反馈', (tester) async {
      await tester.pumpWidget(host(card(refreshing: true)));
      await tester.pump();

      expect(find.byType(AppSpinner), findsOneWidget);
      expect(find.byIcon(PhosphorIconsRegular.arrowClockwise), findsNothing);
    });

    testWidgets('失败态保留最短重试路径', (tester) async {
      var retries = 0;
      await tester.pumpWidget(
        host(card(error: '签到信息拉取失败，请稍后重试', onRetry: () => retries++)),
      );
      await tester.pumpAndSettle();

      expect(find.text('签到信息拉取失败，请稍后重试'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(retries, 1);
    });

    testWidgets('未登录教务时给出「去登录」而非「重试」', (tester) async {
      await tester.pumpWidget(host(card(error: '请先登录教务系统', onRetry: () {})));
      await tester.pumpAndSettle();

      expect(find.text('请先登录教务系统'), findsOneWidget);
      expect(find.text('去登录'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('两种来源用同一套排布，只有徽标和底色不同', (tester) async {
      await tester.pumpWidget(
        host(
          card(
            targets: <SignTarget>[
              SignTarget.fromRollcall(rollcall()),
              SignTarget.fromActivity(activity()),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('一网畅学'), findsOneWidget);
      expect(find.text('学习通'), findsOneWidget);
      expect(find.text('2 个'), findsOneWidget);
      // 两条签到各一个按钮，文案来自 SignKind
      expect(find.widgetWithText(FilledButton, '输入口令'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '去签到'), findsOneWidget);
    });

    testWidgets('点按钮把对应 target 交回页面', (tester) async {
      SignTarget? tapped;
      final target = SignTarget.fromRollcall(rollcall());
      await tester.pumpWidget(
        host(card(targets: <SignTarget>[target], onSign: (t) => tapped = t)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('输入口令'));
      await tester.pumpAndSettle();
      expect(tapped?.courseName, '高等数学');
    });

    testWidgets('已签到 / 已结束的按钮是禁用的', (tester) async {
      await tester.pumpWidget(
        host(
          card(
            targets: <SignTarget>[
              SignTarget.fromRollcall(rollcall(status: 'signed')),
              SignTarget.fromRollcall(rollcall(expired: true)),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in <String>['已签到', '已结束']) {
        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, label),
        );
        expect(button.onPressed, isNull, reason: '$label 不该还能点');
      }
    });
  });
}
