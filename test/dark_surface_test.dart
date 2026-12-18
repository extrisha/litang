import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/app_appearance.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/chaoxing/chaoxing_course_detail.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/sign/sign_target.dart';
import 'package:project_usst/pages/about_page.dart';
import 'package:project_usst/pages/chaoxing_exam_detail_page.dart';
import 'package:project_usst/pages/homework_submit_page.dart';
import 'package:project_usst/pages/internal/widgets/section_card.dart';
import 'package:project_usst/pages/life/widgets/life_exam_card.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';
import 'package:project_usst/pages/life/widgets/rollcall_card.dart';
import 'package:project_usst/pages/login_page.dart';
import 'package:project_usst/pages/settings_page.dart';
import 'package:project_usst/widgets/app_surfaces.dart';
import 'package:project_usst/widgets/app_tile.dart';

void _noop() {}

class _MemSessionStore extends SessionStore {
  @override
  Future<StoredSession?> load() async => null;

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<void> clear() async {}
}

/// 深色适配的"白底漏网"检查。
///
/// 深色模式下最刺眼的 bug 就是某块底色还写着 `Colors.white`（浅色下与
/// `palette.card` 同值，所以浅色渲染看不出来），一开深色就出现一块白天板。
/// 这里把页面挂到深色主题下，直接断言**没有任何白色面**。
void main() {
  Future<void> pumpDark(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.dark(), home: page));
    await tester.pumpAndSettle();
  }

  /// 找出所有"面"是纯白的 widget（Material / ColoredBox / 带 color 的 Container）
  List<String> whiteSurfaces(WidgetTester tester) {
    final found = <String>[];
    for (final element in find.byType(Material).evaluate()) {
      final material = element.widget as Material;
      if (material.color == Colors.white) {
        found.add(
          'Material(color: Colors.white) → ${element.widget.runtimeType}',
        );
      }
    }
    for (final element in find.byType(ColoredBox).evaluate()) {
      final box = element.widget as ColoredBox;
      if (box.color == Colors.white) {
        found.add('ColoredBox(color: Colors.white)');
      }
    }
    for (final element in find.byType(Container).evaluate()) {
      final container = element.widget as Container;
      final decoration = container.decoration;
      if (decoration is BoxDecoration && decoration.color == Colors.white) {
        found.add('Container(BoxDecoration(color: Colors.white))');
      }
      if (container.color == Colors.white) {
        found.add('Container(color: Colors.white)');
      }
    }
    return found;
  }

  testWidgets('设置页在深色下没有白色面，且不展示未完成校准提示', (tester) async {
    AppAppearance.instance.debugSet(AppearanceMode.dark);
    addTearDown(AppAppearance.instance.debugReset);
    await pumpDark(tester, const SettingsPage());
    expect(
      whiteSurfaces(tester),
      isEmpty,
      reason: '深色下还有白底块，说明某处仍写死 Colors.white（应改成 context.palette.card）',
    );
    expect(find.textContaining('仍在校准'), findsNothing);
    // 顺带确认页面底色确实是深色主题的 bg
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, AppPalette.dark.bg);
  });

  testWidgets('关于页在深色下没有白色面', (tester) async {
    await pumpDark(tester, const AboutPage());
    expect(whiteSurfaces(tester), isEmpty);
  });

  testWidgets('深色下设置页的分组卡片用的是 palette.card', (tester) async {
    await pumpDark(tester, const SettingsPage());
    // 「深色模式」这一行所在的祖先链里应该有一层是深色卡片底
    final materials = tester.widgetList<Material>(
      find.ancestor(of: find.text('深色模式'), matching: find.byType(Material)),
    );
    expect(
      materials.any((m) => m.color == AppPalette.dark.card),
      isTrue,
      reason: '分组卡片没用 palette.card，深色下会是一块白板',
    );
  });

  // -------------------------------------------------------------------------
  // 分组卡片里的可点行必须**贴到卡片边缘**。
  //
  // 踩过的坑：SectionCard 给卡片加了 4px 左右内边距，行比卡片窄 4px，
  // 按下整行变暗时左右各漏一条没被染到的浅色竖边（看着像"没占满"）。
  // -------------------------------------------------------------------------
  testWidgets('分组卡片里的行与卡片同宽（按下才不会漏竖边）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: SectionCard(
              title: '分组',
              children: <Widget>[
                AppTile(title: '一行', icon: Icons.settings, onTap: _noop),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cardWidth = tester.getSize(find.byType(AppCard)).width;
    final rowWidth = tester.getSize(find.byType(AppTile)).width;
    expect(rowWidth, cardWidth, reason: '行比卡片窄，按下时的变暗层就盖不满，左右会漏竖边');
  });

  testWidgets('登录页、作业提交页与学习通考试详情页在深色下没有白色面', (tester) async {
    await pumpDark(
      tester,
      LoginPage(auth: JwglAuth.forTesting(_MemSessionStore())),
    );
    expect(whiteSurfaces(tester), isEmpty);

    await pumpDark(
      tester,
      HomeworkSubmitPage(
        title: '实验报告',
        subtitle: '大学物理',
        onSubmit: (_) async {},
      ),
    );
    expect(whiteSurfaces(tester), isEmpty);

    await pumpDark(
      tester,
      const ChaoxingExamDetailPage(
        course: ChaoxingCourse(
          courseId: '1',
          classId: '2',
          cpi: '3',
          name: '高等数学',
        ),
        exam: ChaoxingExam(
          id: '10',
          title: '期中测验',
          status: '待考',
          remaining: '剩余 2 天',
        ),
      ),
    );
    expect(whiteSurfaces(tester), isEmpty);
  });

  testWidgets('校园服务核心卡片在深色下没有白色面', (tester) async {
    await pumpDark(
      tester,
      Scaffold(
        backgroundColor: AppPalette.dark.bg,
        body: ListView(
          children: <Widget>[
            RollcallCard(
              targets: const <SignTarget>[],
              error: null,
              refreshing: false,
              onRetry: _noop,
              onSign: (_) {},
            ),
            LifeExamCard(
              now: () => DateTime(2026, 1, 1),
              exams: const <LmsExam>[
                LmsExam(
                  courseName: '线性代数',
                  examName: '期末考试',
                  termLabel: '2026-1',
                  timeText: '2026-01-10 09:00',
                  location: '一教 101',
                  teacher: '张老师',
                ),
              ],
            ),
            LifeTodoCard(
              todos: <LmsTodo>[
                LmsTodo(
                  id: 1,
                  courseId: 100,
                  title: '第一次作业',
                  courseName: '高等数学',
                  type: '作业',
                  deadline: DateTime(2026, 12, 1),
                ),
              ],
              cxWorks: const <ChaoxingWork>[],
              onOpenTodo: (_) {},
              onOpenCxWork: (_) {},
            ),
          ],
        ),
      ),
    );
    expect(whiteSurfaces(tester), isEmpty);
  });
}
