import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/data/notice_search.dart';
import 'package:project_usst/data/notice_source.dart';

List<Notice> _syntheticNotices(int count) => <Notice>[
  for (var i = 0; i < count; i++)
    Notice(
      dept: i.isEven ? '教务处' : '研究生院',
      kind: i % 3 == 0 ? '通知' : '教学',
      title: i % 100 == 0
          ? '【本科教学】关于2026年暑假后勤服务开放及第 $i 批课程调整安排的通知'
          : i % 50 == 0
          ? '关于2026年全国大学英语四、六级等级考试报名的第 $i 号通知'
          : '关于开展 2026 年度第 $i 批教学检查与质量评估工作的公告',
      publishedAt: DateTime(2026, 10, i % 28 + 1),
      url: 'https://jwc.usst.edu.cn/c$i/page.htm',
    ),
];

void main() {
  test('NoticeSearchIndex 大数据集性能基准与正确性', () {
    final file = File('tools/notice-sync/out/notices.json');
    final notices = file.existsSync()
        ? (RemoteNoticeSource.parseFeed(file.readAsStringSync())?.notices ??
              _syntheticNotices(7500))
        : _syntheticNotices(7500);

    final swBuild = Stopwatch()..start();
    final index = NoticeSearchIndex.build(notices);
    swBuild.stop();

    const queries = <String>[
      '寒假',
      '四六级报名',
      '暑假放假安排',
      '寒假什么时候开始',
      '奖学金',
      '通知',
      '人工智能',
      '2026',
      '补考',
      '空教室',
    ];

    final swSearch = Stopwatch()..start();
    final counts = <String, int>{};
    for (final q in queries) {
      counts[q] = index.search(q, college: '光电学院', limit: 60).length;
    }
    swSearch.stop();

    debugPrint(
      '[bench] docs=${notices.length}, build=${swBuild.elapsedMilliseconds}ms, '
      '${queries.length} queries total=${swSearch.elapsedMilliseconds}ms '
      '(avg ${(swSearch.elapsedMicroseconds / queries.length / 1000).toStringAsFixed(2)}ms)',
    );
    debugPrint('[bench] hits=$counts');

    expect(notices.length, greaterThanOrEqualTo(7500));
    expect(counts['四六级报名'] ?? 0, greaterThan(0));
  });
}
