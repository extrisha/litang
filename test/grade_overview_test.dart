import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/jwc/grade_api.dart';
import 'package:project_usst/data/jwc/grade_repository.dart';
import 'package:project_usst/pages/grades_page.dart';

const String _detailHtml =
    '<table><tbody>'
    '<tr><td valign="middle">【 平时 】</td><td valign="middle">40%</td><td valign="middle">85&nbsp;</td></tr>'
    '<tr><td valign="middle">【 期末 】</td><td valign="middle">60%</td><td valign="middle">78&nbsp;</td></tr>'
    '<tr><td valign="middle">【 总评 】</td><td valign="middle">&nbsp;</td><td valign="middle">81&nbsp;</td></tr>'
    '</tbody></table>';

Grade _grade(
  String name,
  String term,
  double credit,
  double gpa,
  String score,
  double value,
) {
  return Grade(
    name: name,
    code: 'x',
    termLabel: term,
    credit: credit,
    gradePoint: gpa,
    scoreText: score,
    scoreValue: value,
    courseKind: '学科基础课程',
    teacher: '老师',
    key: 'k',
    kchId: 'kch',
    jxbId: 'jxb',
    xnm: '2026',
    xqm: '3',
  );
}

void main() {
  group('GradeApi.parseDetail', () {
    test('解析平时 / 期末 / 总评', () {
      final items = GradeApi.parseDetail(_detailHtml);
      expect(items.length, 3);
      expect(items[0].name, '平时');
      expect(items[0].ratio, '40%');
      expect(items[0].score, '85');
      expect(items[1].name, '期末');
      expect(items[2].name, '总评');
    });

    test('没有任何分项时返回空列表', () {
      expect(GradeApi.parseDetail('<table><tbody></tbody></table>'), isEmpty);
    });
  });

  group('Grade.detailOf', () {
    test('按关键字找分项', () {
      final grade = _grade(
        '高等数学',
        '2025-2026 第2学期',
        4,
        3.5,
        '88',
        88,
      ).copyWith(details: GradeApi.parseDetail(_detailHtml));
      expect(grade.hasDetail, isTrue);
      expect(grade.detailOf('平时')!.score, '85');
      expect(grade.detailOf('期末')!.score, '78');
      expect(grade.detailOf('不存在的分项'), isNull);
    });
  });

  group('GradeSnapshot 学期筛选', () {
    final snapshot = GradeSnapshot(
      updatedAt: DateTime(2026, 10, 22),
      grades: <Grade>[
        _grade('大学物理', '2025-2026 第2学期', 4, 3.0, '80', 80),
        _grade('高等数学', '2025-2026 第2学期', 4, 4.0, '90', 90),
        _grade('学科导论', '2025-2026 第1学期', 2, 4.0, '92', 92),
        _grade('体育', '2025-2026 第1学期', 1, 2.0, '70', 70),
      ],
    );

    test('学期列表按最新在前排序', () {
      expect(snapshot.terms, <String>['2025-2026 第2学期', '2025-2026 第1学期']);
    });

    test('选中学期只用该学期课程计算绩点', () {
      final summary = snapshot.summaryForTerm('2025-2026 第2学期');
      expect(summary.weightedGpa, closeTo(3.5, 0.0001));
      expect(summary.weightedAverage, closeTo(85.0, 0.0001));
      expect(summary.courseCount, 2);
      expect(summary.totalCredits, closeTo(8.0, 0.0001));
    });

    test('不选学期时是全部课程的总绩点', () {
      final summary = snapshot.summaryForTerm(null);
      // (3*4 + 4*4 + 4*2 + 2*1) / 11 = 3.4545...
      expect(summary.weightedGpa, closeTo((12 + 16 + 8 + 2) / 11, 0.0001));
      expect(summary.totalCredits, closeTo(11.0, 0.0001));
      expect(summary.courseCount, 4);
    });

    test('快照序列化保留分项成绩', () {
      final withDetail = GradeSnapshot(
        updatedAt: DateTime(2026, 10, 22, 8, 0),
        grades: <Grade>[
          _grade(
            '高等数学',
            '2025-2026 第2学期',
            4,
            3.5,
            '88',
            88,
          ).copyWith(details: GradeApi.parseDetail(_detailHtml)),
        ],
      );
      final restored = GradeSnapshot.fromJson(withDetail.toJson());
      expect(restored.grades.length, 1);
      expect(restored.grades.first.details.length, 3);
      expect(restored.grades.first.detailOf('期末')!.score, '78');
    });
  });

  group('绩点档位', () {
    test('八档边界按学校口径（4.5 → 1.0，每 0.5 一档，0 不及格）', () {
      expect(GradeTier.of(4.5), GradeTier.g45);
      expect(GradeTier.of(4.49), GradeTier.g40);
      expect(GradeTier.of(4.0), GradeTier.g40);
      expect(GradeTier.of(3.99), GradeTier.g35);
      expect(GradeTier.of(3.5), GradeTier.g35);
      expect(GradeTier.of(3.49), GradeTier.g30);
      expect(GradeTier.of(3.0), GradeTier.g30);
      expect(GradeTier.of(2.99), GradeTier.g25);
      expect(GradeTier.of(2.5), GradeTier.g25);
      expect(GradeTier.of(2.49), GradeTier.g20);
      expect(GradeTier.of(2.0), GradeTier.g20);
      expect(GradeTier.of(1.99), GradeTier.g15);
      expect(GradeTier.of(1.5), GradeTier.g15);
      expect(GradeTier.of(1.49), GradeTier.g10);
      expect(GradeTier.of(1.0), GradeTier.g10);
      expect(GradeTier.of(0.99), GradeTier.g00);
      expect(GradeTier.of(0), GradeTier.g00);
      expect(GradeTier.of(null), GradeTier.unknown);
    });

    test('浮点误差不会掉档（4.4999999 仍是 4.5 档）', () {
      expect(GradeTier.of(4.49999999), GradeTier.g45);
      expect(GradeTier.of(2.99999999), GradeTier.g30);
    });

    test('每一档都能当文字色用：白底对比度 ≥ 4.4，深色卡片底 ≥ 4.5', () {
      for (final tier in GradeTier.values) {
        final ratio = _contrastOnWhite(tier.color);
        expect(
          ratio,
          greaterThanOrEqualTo(4.4),
          reason:
              '${tier.name} (${tier.label}) 浅色对比度只有 ${ratio.toStringAsFixed(2)}',
        );
        final darkRatio = _contrast(tier.darkColor, AppPalette.dark.card);
        expect(
          darkRatio,
          greaterThanOrEqualTo(4.5),
          reason:
              '${tier.name} (${tier.label}) 深色对比度只有 '
              '${darkRatio.toStringAsFixed(2)}',
        );
      }
      expect(
        AppGrade.color(4.5, brightness: Brightness.dark),
        GradeTier.g45.darkColor,
      );
    });

    test('相邻档可辨：色相/明度/饱和度至少有一项拉开', () {
      const ordered = <GradeTier>[
        GradeTier.g45,
        GradeTier.g40,
        GradeTier.g35,
        GradeTier.g30,
        GradeTier.g25,
        GradeTier.g20,
        GradeTier.g15,
        GradeTier.g10,
        GradeTier.g00,
      ];
      for (var i = 1; i < ordered.length; i++) {
        final a = HSVColor.fromColor(ordered[i - 1].color);
        final b = HSVColor.fromColor(ordered[i].color);
        final hueGap = (a.hue - b.hue).abs();
        final hueDiff = hueGap > 180 ? 360 - hueGap : hueGap;
        final valueDiff = (a.value - b.value).abs();
        final satDiff = (a.saturation - b.saturation).abs();
        expect(
          hueDiff >= 25 || valueDiff >= 0.08 || satDiff >= 0.2,
          isTrue,
          reason:
              '${ordered[i - 1].name} → ${ordered[i].name} 太接近'
              '（色相 ${hueDiff.toStringAsFixed(0)}°，明度 ${valueDiff.toStringAsFixed(2)}，'
              '饱和 ${satDiff.toStringAsFixed(2)}）',
        );
      }
    });

    test('高低分都收敛：低分不报警，只有 0 分才用灰红', () {
      // 1.0 档是中性石板灰（R≈G≈B），不吓人
      final pass = GradeTier.g10.color;
      expect((pass.r - pass.b).abs(), lessThan(0.12));
      // 只有 0 分带红，而且是不饱和的灰红
      final fail = GradeTier.g00.color;
      expect(fail.r, greaterThan(fail.g));
      expect(fail.r - fail.g, lessThan(0.3));
    });

    test('旧入口 AppColors.gradeColor 委托到新档位', () {
      expect(AppColors.gradeColor(4.5), GradeTier.g45.color);
      expect(AppColors.gradeColor(3.7), GradeTier.g35.color);
      expect(AppColors.gradeColor(2.1), GradeTier.g20.color);
      expect(AppColors.gradeColor(0.5), GradeTier.g00.color);
      expect(AppColors.gradeColor(null), GradeTier.unknown.color);
    });

    test('浅底与描边由主色派生', () {
      for (final tier in GradeTier.values) {
        expect(tier.background.a, closeTo(0.09, 0.001));
        expect(tier.border.a, closeTo(0.24, 0.001));
        expect(tier.background.r, tier.color.r);
      }
    });
  });

  group('GradesPage 首屏自动补齐分项', () {
    setUp(() async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      CacheStore.clearMemory();
      await GradeRepository.clear();
    });

    tearDown(() async {
      CacheStore.clearMemory();
      await GradeRepository.clear();
    });

    testWidgets('进入成绩总览页自动加载并展示平时与期末成绩，无需手动下拉刷新', (tester) async {
      final store = _MemSessionStore(
        StoredSession(
          username: '20260001',
          password: null,
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = JwglAuth.forTesting(
        store,
        clientFactory: (_) => _OnlineGradeClient(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: GradesPage(auth: auth),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('高等数学'), findsOneWidget);
      expect(find.text('平时 85（40%）'), findsOneWidget);
      expect(find.text('期末 90（60%）'), findsOneWidget);
    });
  });
}

class _MemSessionStore extends SessionStore {
  _MemSessionStore(this.stored);

  StoredSession? stored;

  @override
  Future<StoredSession?> load() async => stored;

  @override
  Future<String> loadUsername() async => stored?.username ?? '';

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _OnlineGradeClient extends CasClient {
  @override
  Future<bool> checkSession() async => true;

  @override
  Future<Response<String>> getJson(Uri uri, {Map<String, String>? data}) async {
    final String body;
    if (uri.path.contains('cxDgXscj')) {
      body = jsonEncode(<String, Object>{
        'totalCount': 1,
        'items': <Map<String, Object>>[
          <String, Object>{
            'kcmc': '高等数学',
            'kch': '1001',
            'kch_id': 'kch1',
            'jxb_id': 'jxb1',
            'xnm': '2026',
            'xqm': '3',
            'xnmmc': '2026-2027',
            'xqmmc': '1',
            'xf': '4.0',
            'jd': '3.50',
            'bfzcj': '88',
            'cj': '88',
            'kcxzmc': '学科基础课程',
          },
        ],
      });
    } else if (uri.path.contains('cxXsfxcjIndex')) {
      body = jsonEncode(<String, Object>{
        'items': <Map<String, Object>>[
          <String, Object>{
            'jxb_id': 'jxb1',
            'pscj': '85',
            'psbl': '40',
            'qmcj': '90',
            'qmbl': '60',
            'bfzcj': '88',
          },
        ],
      });
    } else {
      body = '{}';
    }
    return Response<String>(
      requestOptions: RequestOptions(path: uri.toString()),
      statusCode: 200,
      data: body,
    );
  }
}

double _linear(double v) =>
    v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _linear(c.r) + 0.7152 * _linear(c.g) + 0.0722 * _linear(c.b);

double _contrastOnWhite(Color c) => 1.05 / (_luminance(c) + 0.05);

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
