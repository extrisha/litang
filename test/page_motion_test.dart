import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_navigator_observer.dart';

/// 两条动效约定：
///   1. 内页跳转走**淡入淡出**（和底部切 tab 同一套语言），不再是整屏滑动；
///   2. 跳转/返回时收掉键盘 —— 否则从内页返回，上一页的输入框会把焦点抢回来、
///      键盘自己又弹出来（"退出时错误地拉起键盘"）。
void main() {
  group('页面转场', () {
    testWidgets('内页跳转用 FadeTransition，而不是滑动', (tester) async {
      late Widget transition;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) {
              final route = MaterialPageRoute<void>(
                builder: (_) => const SizedBox(),
              );
              transition = const AppPageTransitionsBuilder().buildTransitions(
                route,
                context,
                const AlwaysStoppedAnimation<double>(0.5),
                const AlwaysStoppedAnimation<double>(1),
                const Text('page'),
              );
              return const SizedBox();
            },
          ),
        ),
      );

      expect(transition, isA<FadeTransition>());
      expect(
        tester.widgetList<SlideTransition>(find.byType(SlideTransition)).length,
        0,
      );
    });

    testWidgets('系统开了「移除动画」时直接切页（不淡化）', (tester) async {
      late Widget transition;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(
              builder: (context) {
                final route = MaterialPageRoute<void>(
                  builder: (_) => const SizedBox(),
                );
                transition = const AppPageTransitionsBuilder().buildTransitions(
                  route,
                  context,
                  const AlwaysStoppedAnimation<double>(0.5),
                  const AlwaysStoppedAnimation<double>(1),
                  const Text('page'),
                );
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      expect(transition, isA<Text>());
    });
  });

  group('跳转时收键盘', () {
    Widget host({
      required FocusNode fieldFocus,
      required GlobalKey<NavigatorState> navKey,
    }) => MaterialApp(
      theme: AppTheme.light(),
      navigatorKey: navKey,
      navigatorObservers: <NavigatorObserver>[DismissKeyboardObserver()],
      home: Scaffold(body: TextField(focusNode: fieldFocus, autofocus: false)),
    );

    testWidgets('从内页返回后，上一页的输入框不会重新获得焦点', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final fieldFocus = FocusNode();
      addTearDown(fieldFocus.dispose);

      await tester.pumpWidget(host(fieldFocus: fieldFocus, navKey: navKey));
      await tester.pumpAndSettle();

      // 先让输入框拿到焦点（模拟"搜索框刚打完字"）
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(fieldFocus.hasFocus, isTrue);

      // 点进内页
      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('内页')),
        ),
      );
      await tester.pumpAndSettle();
      expect(fieldFocus.hasFocus, isFalse, reason: '进内页时键盘就该收起');

      // 退回上一页
      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(
        fieldFocus.hasFocus,
        isFalse,
        reason: '返回时不该把焦点还给上一页的输入框（否则键盘又弹出来）',
      );
    });

    testWidgets('新页自己的 autofocus 不会被误杀', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final fieldFocus = FocusNode();
      addTearDown(fieldFocus.dispose);

      await tester.pumpWidget(host(fieldFocus: fieldFocus, navKey: navKey));
      await tester.pumpAndSettle();

      final searchFocus = FocusNode();
      addTearDown(searchFocus.dispose);
      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: TextField(focusNode: searchFocus, autofocus: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(searchFocus.hasFocus, isTrue, reason: '搜索页打开就该聚焦');
    });
  });
}
