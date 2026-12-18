import 'package:dio/dio.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/data/jwc/course_api.dart';

const String _sample =
    '{'
    '"xsxx": {"XNM": "2026", "XQM": "3", "XNMC": "2026-2027", "XQMMC": "1"},'
    '"kbList": ['
    '{"kcmc": "高等数学", "xqj": "1", "jcs": "1-2", "cdmc": "一教146", "xm": "张三"},'
    '{"kcmc": "大学物理", "xqj": "3", "jcs": "5", "cdmc": "三教101", "xm": "李四"},'
    '{"kcmc": "高等数学", "xqj": "1", "jcs": "1-2", "cdmc": "一教146", "xm": "张三"}'
    ']'
    '}';

class _TermClient extends CasClient {
  _TermClient(this.body);
  final String body;
  final calls = <Map<String, String>?>[];

  @override
  Future<Response<String>> getJson(Uri uri, {Map<String, String>? data}) async {
    calls.add(data);
    return Response<String>(
      requestOptions: RequestOptions(path: uri.toString()),
      statusCode: 200,
      data: body,
    );
  }
}

void main() {
  test('解析学年与学期组合，忽略空项、重复项及无效代码', () async {
    const html = '''
      <select name="xnm">
        <option value="2025">旧</option><option value='2026'>新</option>
        <option value="2025"></option><option value="25"></option>
      </select>
      <SELECT id='xqm'>
        <option value=""></option><option value="bad"></option>
        <option value=3></option><option value="12"></option>
        <option value='16'></option>
      </SELECT>
    ''';
    final terms = CourseApi.parseTermOptions(html);
    expect(terms.map((t) => t.id), [
      '2026_16',
      '2026_12',
      '2026_3',
      '2025_16',
      '2025_12',
      '2025_3',
    ]);
    expect(CourseApi.parseTermOptions(''), isEmpty);
    expect(await CourseApi(_TermClient(html)).fetchTermOptions(), terms);
    expect(CourseTermOption.fromJson(terms.first.toJson()), terms.first);
    expect(CourseTermOption.fromJson({}), isNull);
  });

  test('学期代码映射与未知代码兜底', () {
    expect(CourseTermOption.formatTermLabel('2026', '3'), '2026-2027 第1学期');
    expect(CourseTermOption.formatTermLabel('2026', '12'), '2026-2027 第2学期');
    expect(CourseTermOption.formatTermLabel('2026', '16'), '2026-2027 第3学期');
    expect(CourseTermOption.formatTermLabel('其他', '9'), '其他 第9学期');
  });

  test('指定学期只发一次请求，空课表缺失学籍时补齐学期', () async {
    final client = _TermClient('{"kbList":[]}');
    final result = await CourseApi(client).fetchTerm('2025', '12');
    expect(client.calls.single, {'xnm': '2025', 'xqm': '12', 'kzlx': 'ck'});
    expect(result.xnm, '2025');
    expect(result.xqm, '12');
    expect(result.termLabel, '2025-2026 第2学期');
    expect(result.courses, isEmpty);
    expect(
      (await CourseApi(_TermClient(_sample)).fetchTerm('2026', '3')).courses,
      hasLength(2),
    );
    await expectLater(
      CourseApi(_TermClient('{}')).fetchTerm('2025', '12'),
      throwsException,
    );
  });

  group('CourseApi.parseKb', () {
    test('解析学期与课程', () {
      final snapshot = CourseApi.parseKb(_sample);
      expect(snapshot.termLabel, '2026-2027 第1学期');
      expect(snapshot.xnm, '2026');
      expect(snapshot.xqm, '3');
      expect(snapshot.courses.length, 2);
    });

    test('课程字段与节次换算正确', () {
      final snapshot = CourseApi.parseKb(_sample);
      final math = snapshot.courses.first;
      expect(math.name, '高等数学');
      expect(math.day, 0);
      expect(math.start, 0);
      expect(math.span, 2);
      expect(math.room, '一教146');
      expect(math.teacher, '张三');
    });

    test('解析学院与班级', () {
      final info = CourseApi.parseUserInfo('<p>健康科学与工程学院 康复25291002班</p>');
      expect(info, isNotNull);
      expect(info!.college, '健康科学与工程学院');
      expect(info.className, '康复25291002班');
    });

    test('「学部 / 教学部」这种不带「学院」的也要认', () {
      final jcxb = CourseApi.parseUserInfo('<p>基础学部 工科试验26200001班</p>');
      expect(jcxb?.college, '基础学部');
      expect(jcxb?.className, '工科试验26200001班');

      final tyb = CourseApi.parseUserInfo('<p>体育教学部 社体25291001班</p>');
      expect(tyb?.college, '体育教学部');
    });

    test('没有学院信息时返回 null', () {
      expect(CourseApi.parseUserInfo('<p>你好</p>'), isNull);
      expect(CourseApi.parseUserInfo(''), isNull);
    });

    test('同一天同一段的重复课去重', () {
      final snapshot = CourseApi.parseKb(_sample);
      expect(snapshot.courses.where((c) => c.name == '高等数学').length, 1);
    });

    test('解析课程号、课程类型与学分', () {
      const raw =
          '{"xsxx":{"XNM":"2026","XQM":"3"},"kbList":['
          '{"kcmc":"编译原理","kch":"COMP3001","kcxzmc":"专业核心课","xf":"3.5","xqj":"2","jcs":"3-4","cdmc":"二教301","xm":"赵老师"}'
          ']}';
      final snapshot = CourseApi.parseKb(raw);
      expect(snapshot.courses.length, 1);
      final c = snapshot.courses.first;
      expect(c.courseCode, 'COMP3001');
      expect(c.courseKind, '专业核心课');
      expect(c.credit, 3.5);
    });
  });
}
