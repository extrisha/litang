import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/lms/todo_api.dart';

class _CapturingCasClient extends CasClient {
  Map<String, String>? lastPostData;
  String responseBody = '{"items":[]}';

  @override
  Future<Response<String>> getJson(Uri uri, {Map<String, String>? data}) async {
    lastPostData = data;
    return Response<String>(
      requestOptions: RequestOptions(path: uri.toString()),
      statusCode: 200,
      data: responseBody,
    );
  }
}

void main() {
  group('LmsApi.parseTodos', () {
    test('解析作业待办', () {
      const raw =
          '{"todo_list":[{'
          '"id": 2046131, "course_id": 151598, "title": "第二章计算作业2", "type": "homework",'
          '"course_name": "工程力学C", "end_time": "2026-10-25T13:59:00Z"}]}';
      final list = LmsApi.parseTodos(raw);
      expect(list.length, 1);
      expect(list.first.title, '第二章计算作业2');
      expect(list.first.courseName, '工程力学C');
      expect(list.first.isHomework, isTrue);
      expect(list.first.typeLabel, '作业');
      expect(list.first.deadline, isNotNull);
    });

    test('解析考试/测验选择题待办', () {
      const raw =
          '{"todo_list":[{'
          '"id": 198887, "course_id": 151502, "title": "科学与工程伦理选择题测验", "type": "exam",'
          '"course_name": "科学与工程伦理", "end_time": "2026-11-05T15:59:00Z"}]}';
      final list = LmsApi.parseTodos(raw);
      expect(list.length, 1);
      expect(list.first.id, 198887);
      expect(list.first.courseId, 151502);
      expect(list.first.title, '科学与工程伦理选择题测验');
      expect(list.first.courseName, '科学与工程伦理');
      expect(list.first.isHomework, isFalse);
      expect(list.first.type, 'exam');
      expect(list.first.typeLabel, '考试');
    });

    test('解析嵌套 course 对象与 activity_type 兼容结构', () {
      const raw =
          '{"todo_list":[{'
          '"id": 198888, "course": {"id": 151502, "name": "科学与工程伦理"}, "title": "第二章测验",'
          '"activity_type": "quiz", "deadline": "2026-11-06T12:00:00Z"}]}';
      final list = LmsApi.parseTodos(raw);
      expect(list.length, 1);
      expect(list.first.id, 198888);
      expect(list.first.courseId, 151502);
      expect(list.first.courseName, '科学与工程伦理');
      expect(list.first.type, 'quiz');
      expect(list.first.isExamOrQuiz, isTrue);
      expect(list.first.typeLabel, '测验');
    });

    test('空/异常数据返回空列表', () {
      expect(LmsApi.parseTodos(''), isEmpty);
      expect(LmsApi.parseTodos('<html>'), isEmpty);
      expect(LmsApi.parseTodos('{"todo_list":[]}'), isEmpty);
    });
  });

  group('LmsApi.parseExams', () {
    test('解析考试安排', () {
      const raw =
          '{"items":[{'
          '"kcmc":"思想道德与法治","ksmc":"2025-2026-2学期期末考试",'
          '"xnmc":"2025-2026","xqmmc":"2","kssj":"未放开不可查",'
          '"jxdd":"申图205;申图205","jsxx":"09053/王素雷"}]}';
      final list = LmsApi.parseExams(raw);
      expect(list.length, 1);
      expect(list.first.courseName, '思想道德与法治');
      expect(list.first.termLabel, '2025-2026 第2学期');
      expect(list.first.location, '申图205');
      expect(list.first.timePending, isTrue);
    });

    test('时间已公布时 timePending 为 false', () {
      const raw = '{"items":[{"kcmc":"高数","kssj":"2026-01-10 09:00~11:00"}]}';
      final list = LmsApi.parseExams(raw);
      expect(list.first.timePending, isFalse);
    });

    test('空/异常数据返回空列表', () {
      expect(LmsApi.parseExams(''), isEmpty);
      expect(LmsApi.parseExams('{"items":[]}'), isEmpty);
    });

    test('畸形 JSON 不抛（解析函数只做解析，错误信息由 fetch 那层给）', () {
      expect(LmsApi.parseExams('{"items":[{"kcmc":'), isEmpty);
      expect(LmsApi.parseExams('{"items":`不是列表`}'), isEmpty);
      expect(LmsApi.parseExams('{"items":["不是对象"]}'), isEmpty);
    });

    test('缺学科/学年字段时 termLabel 不留垃圾（以前会拼出「第学期」）', () {
      final list = LmsApi.parseExams('{"items":[{"kcmc":"高数"}]}');
      expect(list.single.termLabel, isEmpty);

      final onlyYear = LmsApi.parseExams(
        '{"items":[{"kcmc":"高数","xnmc":"2025-2026"}]}',
      );
      expect(onlyYear.single.termLabel, '2025-2026');

      final onlyTerm = LmsApi.parseExams(
        '{"items":[{"kcmc":"高数","xqmmc":"1"}]}',
      );
      expect(onlyTerm.single.termLabel, '第1学期');
    });

    test('考试名称 / 考场 / 老师都要解析出来（以前解析了却不显示）', () {
      final list = LmsApi.parseExams(
        '{"items":[{"kcmc":"思想道德与法治","ksmc":"2025-2026-2学期期末考试",'
        '"jxdd":"申图205;申图205","jsxx":"09053/王素雷",'
        '"kssj":"2026-01-10 09:00~11:00"}]}',
      );
      final exam = list.single;
      expect(exam.examName, '2025-2026-2学期期末考试');
      expect(exam.room, '申图205');
      expect(exam.teacher, '09053/王素雷');
    });

    test('startAt：能解析的给时间，未公布给 null（排序用）', () {
      final known = LmsApi.parseExams(
        '{"items":[{"kcmc":"高数","kssj":"2026-01-10 09:00~11:00"}]}',
      ).single;
      expect(known.startAt, DateTime(2026, 1, 10, 9));

      final pending = LmsApi.parseExams(
        '{"items":[{"kcmc":"高数","kssj":"未放开不可查"}]}',
      ).single;
      expect(pending.startAt, isNull);
      expect(pending.timePending, isTrue);
    });

    test('学期 id 拆成教务要的 xnm/xqm 编码；拆不出来就不限学期', () {
      expect(LmsApi.splitTerm('2025-2026-1'), (xn: '2025', xq: '3'));
      expect(LmsApi.splitTerm('2025-2026-2'), (xn: '2025', xq: '12'));
      expect(LmsApi.splitTerm('2026-2027-3'), (xn: '2026', xq: '16'));
      expect(LmsApi.splitTerm('2026_3'), (xn: '2026', xq: '3'));
      expect(LmsApi.splitTerm('2026-12'), (xn: '2026', xq: '12'));
      // 拿不到/格式不对：给空串，让请求退化成"不限学期"，而不是查不到
      expect(LmsApi.splitTerm(''), (xn: '', xq: ''));
      expect(LmsApi.splitTerm('2025-2026学年 第一学期'), (xn: '', xq: ''));
      expect(LmsApi.splitTerm('2025-2026-'), (xn: '', xq: ''));
    });

    test('termIdFromCodes 将正方编码转回标准学期 id', () {
      expect(LmsApi.termIdFromCodes('2026', '3'), '2026-2027-1');
      expect(LmsApi.termIdFromCodes('2026', '12'), '2026-2027-2');
      expect(LmsApi.termIdFromCodes('2026', '16'), '2026-2027-3');
      expect(LmsApi.termIdFromCodes('', '3'), '');
      expect(LmsApi.termIdFromCodes('2026', '99'), '');
    });

    test('cdmc 优先于 jxdd，且解析座位号/校区/考试方式并支持缓存往返', () {
      final list = LmsApi.parseExams(
        '{"items":[{"kcmc":"数据结构","ksmc":"期末考试",'
        '"cdmc":"一教101;一教102","jxdd":"原教室202","zwh":"18",'
        '"cdxqmc":"军工路校区","ksfs":"闭卷","kssj":"2027-01-12(08:30-10:30)"}]}',
      );
      final exam = list.single;
      expect(exam.room, '一教101');
      expect(exam.seatNumber, '18');
      expect(exam.campus, '军工路校区');
      expect(exam.examMode, '闭卷');
      expect(exam.roomWithSeat, '一教101 · 18号座');

      final restored = LmsExam.fromCacheJson(exam.toCacheJson())!;
      expect(restored.seatNumber, '18');
      expect(restored.campus, '军工路校区');
      expect(restored.examMode, '闭卷');
    });

    test('parseTimeRange 支持括号/波浪线/单位数/纯日期等多种正方格式', () {
      final bracket = LmsExam.parseTimeRange('2027-01-12(08:30-10:30)');
      expect(bracket, isNotNull);
      expect(bracket!.start, DateTime(2027, 1, 12, 8, 30));
      expect(bracket.end, DateTime(2027, 1, 12, 10, 30));
      expect(bracket.hasClockTime, isTrue);

      final tilde = LmsExam.parseTimeRange('2027-1-5（8:30~10:30）');
      expect(tilde, isNotNull);
      expect(tilde!.start, DateTime(2027, 1, 5, 8, 30));
      expect(tilde.end, DateTime(2027, 1, 5, 10, 30));

      final dateOnly = LmsExam.parseTimeRange('2027-01-12');
      expect(dateOnly, isNotNull);
      expect(dateOnly!.start, DateTime(2027, 1, 12));
      expect(dateOnly.end, isNull);
      expect(dateOnly.hasClockTime, isFalse);

      expect(LmsExam.parseTimeRange('未放开不可查'), isNull);
      expect(LmsExam.parseTimeRange('2027-02-30(08:30-10:30)'), isNull);
    });

    test('fetchExams 实际发送给教务的 xnm/xqm 为正方编码', () async {
      final client = _CapturingCasClient()
        ..responseBody =
            '{"items":[{"kcmc":"高等数学","kssj":"2027-01-12(08:30-10:30)","cdmc":"一教101"}]}';
      final api = LmsApi(client);
      final list = await api.fetchExams(termId: '2026-2027-1');
      expect(client.lastPostData?['xnm'], '2026');
      expect(client.lastPostData?['xqm'], '3');
      expect(list.single.courseName, '高等数学');
      expect(list.single.clockRangeText, '08:30-10:30');
    });
  });
}
