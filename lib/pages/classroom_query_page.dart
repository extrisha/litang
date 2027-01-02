import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_routes.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import 'classroom/empty_classroom_tab.dart';
import 'classroom/school_course_tab.dart';
import 'simple_web_page.dart';

export 'classroom/empty_classroom_tab.dart';
export 'classroom/school_course_tab.dart';
export 'classroom/widgets/classroom_card.dart';
export 'classroom/widgets/school_course_card.dart';

/// 教室查询与全校排课一览页（双 Tab：空教室检索 + 全校课表检索）
class ClassroomQueryPage extends StatelessWidget {
  const ClassroomQueryPage({super.key});

  static const String webTimetableUrl =
      'https://lapp.usst.edu.cn/_web/_customizes/usst/schoolTimetable/mobile/permit/pc/pub/index.html';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tabBar = TabBar(
      indicatorWeight: 3,
      labelStyle: const TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: AppType.body,
      ),
      unselectedLabelStyle: const TextStyle(
        fontWeight: FontWeight.normal,
        fontSize: AppType.body,
      ),
      tabs: <Widget>[
        Tab(
          icon: const Icon(PhosphorIconsRegular.doorOpen, size: 20),
          iconMargin: const EdgeInsets.only(bottom: AppSpace.xs),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 44),
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('空教室', maxLines: 1, softWrap: false),
            ),
          ),
        ),
        Tab(
          icon: const Icon(PhosphorIconsRegular.calendar, size: 20),
          iconMargin: const EdgeInsets.only(bottom: AppSpace.xs),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 44),
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('全校课表', maxLines: 1, softWrap: false),
            ),
          ),
        ),
      ],
    );
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(
          title: const Text('教室与排课'),
          actions: <Widget>[
            IconButton(
              tooltip: '原网页课表',
              icon: const Icon(PhosphorIconsRegular.globe, size: 20),
              onPressed: () {
                Navigator.of(context).push(
                  appRoute<void>(
                    (_) => const SimpleWebPage(
                      title: '全校排课查询',
                      url: webTimetableUrl,
                    ),
                  ),
                );
              },
            ),
          ],
          // 颜色/分隔线来自 tabBarTheme；这里只保留「带图标 Tab」自己的字号与条宽
          bottom: PreferredSize(
            preferredSize: tabBar.preferredSize,
            child: AppCenteredContainer(
              maxWidth: AppContentWidth.wide,
              child: tabBar,
            ),
          ),
        ),
        body: const AppCenteredContainer(
          maxWidth: AppContentWidth.wide,
          child: TabBarView(
            children: <Widget>[EmptyClassroomTab(), SchoolCourseTab()],
          ),
        ),
      ),
    );
  }
}
