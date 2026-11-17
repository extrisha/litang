import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/chaoxing/chaoxing_course_detail.dart';
import 'package:project_usst/data/chaoxing/chaoxing_html.dart';
import 'package:project_usst/pages/chaoxing_exam_detail_page.dart';

class _RedirectExamClient extends ChaoxingClient {
  _RedirectExamClient(this.realUri, this.html);

  final Uri realUri;
  final String html;

  @override
  Future<Response<dynamic>> getPage(
    Uri uri, {
    Map<String, String>? headers,
  }) async => Response<dynamic>(
    requestOptions: RequestOptions(path: realUri.toString()),
    statusCode: 200,
    data: html,
  );
}

/// 真实页面结构（脱敏）：mArg 先被赋成空串，再赋真正的对象；
/// 附件元数据在 property 下，类型分 document / video 两族。
/// 第一个附件名里故意带花括号，用来验证花括号配对不会被字符串带偏。
const _cardsHtml = r'''
<!DOCTYPE html><html><body>
<div class="nullpage"><dd>暂无内容</dd></div>
<script>
(function(){
  mArg = "";

try{
    mArg = {"hiddenConfig":false,"isMirror":false,"attachments":[
      {"type":"document","aid":2426742618,"property":{"size":13809152,
       "hsize":"13.17 MB","module":"insertdoc","name":"第一章 {上} 课件.ppt",
       "type":".ppt","objectid":"aaa111","_jobid":"1632406260440591"}},
      {"type":"video","aid":2426742617,"property":{"size":120341672,
       "hsize":"114.77 MB","module":"insertvideo","name":"绪论视频.flv",
       "type":".flv","objectid":"bbb222"},"objectId":"bbb222"}
    ],"coursename":"某课程","knowledgename":"某章节"};
}catch(e){
}
</script>
</body></html>
''';

void main() {
  test('从 mArg 解析 document / video 两类附件', () {
    final items = ChaoxingCourseDetailApi.parseAttachments(_cardsHtml);

    expect(items, hasLength(2));

    expect(items[0].objectId, 'aaa111');
    expect(items[0].name, '第一章 {上} 课件.ppt');
    expect(items[0].size, 13809152);
    expect(items[0].isVideo, isFalse);

    expect(items[1].objectId, 'bbb222');
    expect(items[1].name, '绪论视频.flv');
    expect(items[1].size, 120341672);
    expect(items[1].isVideo, isTrue);
  });

  test('没有 mArg 的空壳页面返回空列表', () {
    const html = '<html><body><div class="nullpage">暂无内容</div></body></html>';
    expect(ChaoxingCourseDetailApi.parseAttachments(html), isEmpty);
    expect(ChaoxingCourseDetailApi.extractMarg(html), isNull);
  });

  test('attachments 为空数组时返回空列表', () {
    const html = '<script>mArg = {"attachments":[],"coursename":"x"};</script>';
    expect(ChaoxingCourseDetailApi.parseAttachments(html), isEmpty);
  });

  test('缺 objectid 或 name 的附件会被跳过', () {
    const html =
        '<script>mArg = {"attachments":['
        '{"type":"document","property":{"name":"没有id.pdf","size":1}},'
        '{"type":"document","property":{"objectid":"onlyid","size":2}}'
        ']};</script>';
    expect(ChaoxingCourseDetailApi.parseAttachments(html), isEmpty);
  });

  test('property 里缺 objectid 时回退到顶层 objectId', () {
    const html =
        '<script>mArg = {"attachments":[{"type":"video","objectId":"ccc333",'
        '"property":{"name":"视频.mp4","size":10}}]};</script>';
    final items = ChaoxingCourseDetailApi.parseAttachments(html);
    expect(items.single.objectId, 'ccc333');
    expect(items.single.isVideo, isTrue);
    expect(items.single.name, '视频.mp4');
  });

  test('mArg 不是合法 JSON 时返回空而不是抛异常', () {
    const html = r'<script>mArg = {bad json,,};</script>';
    expect(ChaoxingCourseDetailApi.parseAttachments(html), isEmpty);
  });

  group('学习通考试页域名解析', () {
    test('按课程 host 构造考试列表 URI，不再写死 mooc1', () {
      const mooc2Course = ChaoxingCourse(
        courseId: '101',
        classId: '202',
        cpi: '303',
        name: '大学物理',
        host: 'mooc2-ans.chaoxing.com',
      );
      expect(
        ChaoxingCourseDetailApi.examListUri(mooc2Course).toString(),
        'https://mooc2-ans.chaoxing.com/mooc-ans/mooc2/exam/exam-list'
        '?courseid=101&clazzid=202&personid=303',
      );

      const defaultCourse = ChaoxingCourse(
        courseId: '101',
        classId: '202',
        cpi: '303',
        name: '高等数学',
      );
      expect(
        ChaoxingCourseDetailApi.examListUri(defaultCourse).host,
        'mooc1.chaoxing.com',
      );
    });

    test('fetchExams 保留重定向后的实际考试列表 URL 供网页入口使用', () async {
      const course = ChaoxingCourse(
        courseId: '101',
        classId: '202',
        cpi: '303',
        name: '大学物理',
      );
      final redirected = Uri.parse(
        'https://mooc2-ans.chaoxing.com/mooc-ans/mooc2/exam/exam-list'
        '?courseid=101&clazzid=202&personid=303',
      );
      const examHtml = '''
<ul>
  <li>
    <p class="overHidden2">期中考试</p>
    <p class="status">待考</p>
    <span class="numspan"></span>
    <a onclick="goTest('1',999)">进入</a>
  </li>
</ul>
''';
      final exams = await ChaoxingCourseDetailApi(
        _RedirectExamClient(redirected, examHtml),
      ).fetchExams(course);
      expect(exams, hasLength(1));
      expect(exams.single.listUrl, redirected.toString());
      expect(
        ChaoxingExamDetailPage.webExamUrl(course, exams.single),
        redirected.toString(),
      );
    });

    test('HTML 课程表入口与缓存保留 mooc2-ans host', () {
      const html = '''
<a href="https://mooc2-ans.chaoxing.com/mooc-ans/visit/stucoursemiddle?courseid=11&amp;clazzid=22&amp;cpi=33"
   title="离散数学">离散数学</a>
''';
      final rows = ChaoxingHtml.courseRows(html);
      expect(rows.single.host, 'mooc2-ans.chaoxing.com');

      final cached = ChaoxingCourse.fromCacheJson(
        const ChaoxingCourse(
          courseId: '11',
          classId: '22',
          cpi: '33',
          name: '离散数学',
          host: 'mooc2-ans.chaoxing.com',
        ).toCacheJson(),
      );
      expect(cached?.host, 'mooc2-ans.chaoxing.com');
    });
  });
}
