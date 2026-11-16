import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/lms/exam_forum_api.dart';

/// 一网畅学考试解析（`TronExamForumApi.parseExam` / `parseSubmissions`）。
///
/// 这些以前写在 `fetchExam` 里，只能连着网络一起测，于是"字段缺一半会不会崩"
/// 从来没人验过。现在纯函数单独锁：正常 / 空 / 畸形三种输入。
void main() {
  group('parseExam 正常输入', () {
    test('完整字段照搬；分数取最高分口径', () {
      final detail = TronExamForumApi.parseExam(
        <String, dynamic>{
          'title': '  期中测验  ',
          'description': '<p>闭卷<br>90 分钟</p>',
          'start_time': '2026-11-20T09:00:00+08:00',
          'end_time': '2026-11-20T10:30:00+08:00',
          'is_closed': false,
          'is_started': true,
          'subjects_count': 20,
          'total_points': 100,
          'submit_times': 2,
          'submitted_times': 1,
          'course_id': 4321,
        },
        scores: <String, dynamic>{
          'exam_score': 88.5,
          'submissions': <dynamic>[
            <String, dynamic>{
              'score': 88.5,
              'submitted_at': '2026-11-20T10:00:00+08:00',
              'submit_method_text': '手动交卷',
            },
            <String, dynamic>{
              'score': '70',
              'created_at': '2026-11-20T09:40:00+08:00',
            },
          ],
        },
      );

      expect(detail, isNotNull);
      expect(detail!.title, '期中测验', reason: '两侧空格要去掉');
      expect(detail.description, contains('闭卷'));
      expect(detail.description, isNot(contains('<p>')));
      expect(detail.startAt, contains('2026-11-20'));
      expect(detail.status, '进行中');
      expect(detail.subjectsCount, 20);
      expect(detail.totalPoints, 100);
      expect(detail.submitTimes, 2);
      expect(detail.submittedTimes, 1);
      expect(detail.score, 88.5);
      expect(detail.courseId, 4321);
      expect(detail.submissions.length, 2);
      expect(detail.submissions[1].score, 70, reason: '字符串分数也要认');
      expect(detail.submissions[0].methodText, '手动交卷');
    });
  });

  group('parseExam 空输入', () {
    test('全空：没有标题也没有课程 id → null（交给上层报「解析失败」，不是「暂无考试」）', () {
      expect(TronExamForumApi.parseExam(<String, dynamic>{}), isNull);
      expect(
        TronExamForumApi.parseExam(<String, dynamic>{'title': '   '}),
        isNull,
      );
    });

    test('有标题没别的：给一个不崩的空壳', () {
      final detail = TronExamForumApi.parseExam(<String, dynamic>{
        'title': '期末',
      });
      expect(detail, isNotNull);
      expect(detail!.subjectsCount, 0);
      expect(detail.totalPoints, isNull);
      expect(detail.score, isNull);
      expect(detail.submissions, isEmpty);
      expect(detail.closed, isFalse);
      expect(detail.status, '未开始');
      expect(detail.startAt, isEmpty, reason: '没有时间就留空，页面显示「未公布」');
    });
  });

  group('parseExam 畸形输入', () {
    test('submissions 不是列表：当没交过卷，不抛', () {
      final detail = TronExamForumApi.parseExam(
        <String, dynamic>{'title': '小测'},
        scores: <String, dynamic>{'submissions': 'oops'},
      );
      expect(detail, isNotNull);
      expect(detail!.submissions, isEmpty);
    });

    test('submissions 里混着非 Map：跳过脏元素，保留好的', () {
      final list = TronExamForumApi.parseSubmissions(<String, dynamic>{
        'submissions': <dynamic>[
          'garbage',
          null,
          <String, dynamic>{'score': 10, 'submit_method_text': '自动判分'},
        ],
      });
      expect(list.length, 1);
      expect(list.single.score, 10);
    });

    test('数字/布尔字段是字符串或 null：能转就转，转不了退化，绝不抛', () {
      final detail = TronExamForumApi.parseExam(<String, dynamic>{
        'title': '补考',
        'subjects_count': '30',
        'total_points': '60',
        'submit_times': null,
        'course_id': '77',
        'is_closed': 'true',
        'is_started': 1,
      });
      expect(detail, isNotNull);
      // 服务端偶尔把数字给成字符串：以前 `as num?` 会直接抛 TypeError 白屏
      expect(detail!.subjectsCount, 30);
      expect(detail.totalPoints, 60);
      expect(detail.courseId, 77);
      expect(detail.submitTimes, 0, reason: 'null 退化 0');
      expect(detail.closed, isTrue);
      expect(detail.started, isTrue);
    });

    test('时间字段不是 ISO 时间：原样保留，不抛', () {
      final detail = TronExamForumApi.parseExam(<String, dynamic>{
        'title': '随堂测',
        'start_time': '待定',
      });
      expect(detail!.startAt, '待定');
    });
  });
}
