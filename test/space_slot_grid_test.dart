import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/jwc/space_booking_api.dart';
import 'package:project_usst/data/jwc/space_booking_rules.dart';
import 'package:project_usst/pages/space/widgets/space_slot_grid.dart';
import 'package:project_usst/widgets/app_chevron.dart';

/// 明天（不会被判成"已过时"）
DateTime get _future => DateTime.now().add(const Duration(days: 1));

SpaceHourSlot _slot(String start, {bool occupied = false, String desc = ''}) {
  final h = int.parse(start.split(':').first);
  return SpaceHourSlot(
    startHour: start,
    endHour: '${(h + 1).toString().padLeft(2, '0')}:00',
    isOccupied: occupied,
    occupantDesc: desc,
  );
}

Widget _host(Widget child) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

Widget _card({
  List<SpaceHourSlot>? slots,
  SpaceSlotSelection? selection,
  List<SpaceBookedSegment> booked = const <SpaceBookedSegment>[],
  bool loading = false,
  String? error,
  bool allDayOpen = false,
  ValueChanged<SpaceHourSlot>? onTapSlot,
  VoidCallback? onReset,
  Widget? purposeSelector,
}) {
  return SpaceSlotGridCard(
    allDayOpen: allDayOpen,
    slots: slots ?? <SpaceHourSlot>[_slot('08:00'), _slot('09:00')],
    date: _future,
    selection: selection,
    bookedSegments: booked,
    loading: loading,
    error: error,
    onRetry: () {},
    onTapSlot: onTapSlot ?? (_) {},
    onResetSelection: onReset ?? () {},
    purposeSelector: purposeSelector,
  );
}

void main() {
  testWidgets('四种格子状态各有自己的文案', (tester) async {
    await tester.pumpWidget(
      _host(
        _card(
          slots: <SpaceHourSlot>[
            _slot('08:00'),
            _slot('09:00', occupied: true),
            _slot('10:00', occupied: true, desc: '课程占用'),
          ],
          selection: const SpaceSlotSelection(startHour: 8, endHour: 9),
        ),
      ),
    );

    expect(find.text('可预约'), findsOneWidget); // 图例 + 09 号格子… 只数格子
    expect(find.text('已选中'), findsOneWidget);
    expect(find.text('已被约'), findsOneWidget);
    expect(find.text('课程占用'), findsOneWidget);
  });

  testWidgets('选中区间覆盖的格子都算「已选中」，摘要带时长', (tester) async {
    await tester.pumpWidget(
      _host(
        _card(
          slots: <SpaceHourSlot>[
            _slot('08:00'),
            _slot('09:00'),
            _slot('10:00'),
          ],
          selection: const SpaceSlotSelection(startHour: 8, endHour: 10),
        ),
      ),
    );

    expect(find.text('已选中'), findsNWidgets(2));
    expect(find.textContaining('已选：08:00 - 10:00'), findsOneWidget);
    expect(find.textContaining('共 2 小时'), findsOneWidget);
  });

  testWidgets('点可约格子会回调，点已占用格子不会', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      _host(
        _card(
          slots: <SpaceHourSlot>[
            _slot('08:00'),
            _slot('09:00', occupied: true),
          ],
          onTapSlot: (slot) => tapped.add(slot.startHour),
        ),
      ),
    );

    await tester.tap(find.text('08:00 - 09:00'));
    await tester.tap(find.text('09:00 - 10:00'));
    await tester.pump();

    expect(tapped, <String>['08:00']);
  });

  testWidgets('「重置」只回调，不改自己的状态', (tester) async {
    var resets = 0;
    await tester.pumpWidget(
      _host(
        _card(
          selection: const SpaceSlotSelection(startHour: 8, endHour: 9),
          onReset: () => resets++,
        ),
      ),
    );

    await tester.tap(find.text('重置'));
    expect(resets, 1);
    // 状态由页面持有：组件重画之前仍显示已选
    expect(find.textContaining('已选：'), findsOneWidget);
  });

  testWidgets('loading / error 态走统一的三态视图', (tester) async {
    await tester.pumpWidget(_host(_card(loading: true)));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);

    await tester.pumpWidget(_host(_card(error: '时段加载失败')));
    expect(find.text('时段加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('没有时段时按 allDayOpen 给两种文案', (tester) async {
    await tester.pumpWidget(
      _host(_card(slots: <SpaceHourSlot>[], allDayOpen: true)),
    );
    expect(find.text('该空间当天全天开放可预约'), findsOneWidget);

    await tester.pumpWidget(
      _host(_card(slots: <SpaceHourSlot>[], allDayOpen: false)),
    );
    expect(find.text('当天暂无开放时段信息'), findsOneWidget);
  });

  testWidgets('占用明细按段渲染', (tester) async {
    await tester.pumpWidget(
      _host(
        _card(
          booked: const <SpaceBookedSegment>[
            SpaceBookedSegment(
              startTime: '08:00',
              endTime: '10:00',
              statusDesc: '课程',
            ),
            SpaceBookedSegment(
              startTime: '14:00',
              endTime: '15:00',
              statusDesc: '活动',
            ),
          ],
        ),
      ),
    );

    expect(find.text('已被占用时段明细：'), findsOneWidget);
    expect(find.text('08:00 - 10:00'), findsOneWidget);
    expect(find.text('14:00 - 15:00'), findsOneWidget);
    expect(find.text('课程'), findsOneWidget);
    expect(find.text('活动'), findsOneWidget);
  });

  testWidgets('用途选择器按 slot 组合：不传就不显示', (tester) async {
    await tester.pumpWidget(_host(_card()));
    expect(find.text('选择用途'), findsNothing);

    await tester.pumpWidget(
      _host(_card(purposeSelector: const SpacePurposeSelectorStub())),
    );
    expect(find.text('选择用途'), findsOneWidget);
  });

  testWidgets('2x 字号 + 320 宽不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: _card(
                slots: <SpaceHourSlot>[
                  _slot('08:00'),
                  _slot('09:00', occupied: true),
                ],
                selection: const SpaceSlotSelection(startHour: 8, endHour: 9),
                booked: const <SpaceBookedSegment>[
                  SpaceBookedSegment(
                    startTime: '08:00',
                    endTime: '10:00',
                    statusDesc: '课程',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '时段格子使用 AnimatedContainer 与继承默认字体的 AnimatedDefaultTextStyle，用途选择器支持箭头翻转',
    (tester) async {
      final anchorKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light().copyWith(
            textTheme: AppTheme.light().textTheme.apply(
              fontFamily: 'LitangDesktopSans',
            ),
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: _card(
                purposeSelector: SpacePurposeSelector(
                  anchorKey: anchorKey,
                  label: '选择用途',
                  selected: false,
                  open: true,
                  maxHours: 2,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(SpaceSlotGridCard),
          matching: find.byType(AnimatedContainer),
        ),
        findsWidgets,
      );
      final animatedText = tester.widget<AnimatedDefaultTextStyle>(
        find
            .ancestor(
              of: find.text('08:00 - 09:00'),
              matching: find.byType(AnimatedDefaultTextStyle),
            )
            .first,
      );
      expect(animatedText.style.fontFamily, 'LitangDesktopSans');

      final chevron = tester.widget<AppChevronFlip>(
        find.descendant(
          of: find.byType(SpacePurposeSelector),
          matching: find.byType(AppChevronFlip),
        ),
      );
      expect(chevron.open, isTrue);
    },
  );
}

/// 测试用的极简"用途选择器"：验证卡片只负责留位置。
class SpacePurposeSelectorStub extends StatelessWidget {
  const SpacePurposeSelectorStub({super.key});

  @override
  Widget build(BuildContext context) {
    return const Text('选择用途');
  }
}
