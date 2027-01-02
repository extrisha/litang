import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_notice.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_detail_header.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/cas_client.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/chaoxing/chaoxing_course_detail.dart';
import '../widgets/cookie_web_view.dart';
import 'simple_web_page.dart';
import '../widgets/async_state.dart';
import '../widgets/app_scroll_list.dart';

/// 学习通考试详情。
///
/// 按「考试不要乱动」的原则：
///   - 已结束/已完成且有答卷分析地址 → 页面里内嵌答卷与得分分析；
///   - 还没做完的 → 只给信息 + 一个「去网页参加考试」的入口（实际作答在网页里）。
///
/// 答卷页是服务端渲染的静态 HTML，所以我们先用带 cookie 的 HTTP 请求把 HTML
/// 抓下来再交给 WebView 渲染。这样即使 WebView 里的 cookie 不被站点认可
/// （之前就是一点进去跳登录页），也能正常看到内容。
class ChaoxingExamDetailPage extends StatefulWidget {
  const ChaoxingExamDetailPage({
    super.key,
    required this.exam,
    required this.course,
  });

  final ChaoxingExam exam;
  final ChaoxingCourse course;

  /// 解析「去网页查看 / 参加考试」的目标地址：优先用抓取考试时记录的实际页面域名，
  /// 没有时按课程所属域名构造列表页，避免硬编码 `mooc1.chaoxing.com`。
  static String webExamUrl(ChaoxingCourse course, ChaoxingExam exam) =>
      exam.listUrl.isNotEmpty
      ? exam.listUrl
      : ChaoxingCourseDetailApi.examListUri(course).toString();

  @override
  State<ChaoxingExamDetailPage> createState() => _ChaoxingExamDetailPageState();
}

class _ChaoxingExamDetailPageState extends State<ChaoxingExamDetailPage> {
  String? _html;
  bool _loading = true;

  /// 抓下来的 HTML 看着像登录页：说明 cookie 已经不被服务端认可。
  bool _loginRequired = false;

  /// 只靠长度判断不够：登录页也有好几千字符，原来会被当成「正常答卷页」
  /// 直接塞进 WebView，用户看到的是一个登录表单，却不知道是 cookie 失效。
  static bool _looksLikeLoginPage(String body) =>
      body.contains('passport2.chaoxing.com/login') ||
      body.contains('请输入密码') ||
      body.contains('id="loginForm"');

  bool get _finished =>
      widget.exam.status.contains('已完成') || widget.exam.status.contains('已批阅');

  bool get _hasAnalysis => widget.exam.analysisUrl.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_finished || !_hasAnalysis) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final client = ChaoxingAuth.instance.client;
      if (client != null) {
        final resp = await client.getPage(Uri.parse(widget.exam.analysisUrl));
        final body = (resp.data as String?) ?? '';
        if (_looksLikeLoginPage(body)) {
          _loginRequired = true;
        } else if (body.length > 1000) {
          // 太长/太短都不太像正常答卷页，宁可回退到直接加载
          _html = body;
        }
      }
    } catch (e) {
      // 抓不到就回退成直接打开网址
      debugPrint('[chaoxing] 答卷页抓取失败: $e');
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_finished && _hasAnalysis) {
      return _analysisPage();
    }
    return _infoPage(context);
  }

  Widget _analysisPage() {
    final p = context.palette;
    final cookies =
        ChaoxingAuth.instance.client?.jar.cookies ?? const <CasCookie>[];
    final exam = widget.exam;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('答卷与得分分析')),
      body: AppCenteredContainer(
        maxWidth: AppContentWidth.reading,
        child: Column(
          children: <Widget>[
            // 原来是通栏白底块：栏（现在是页面底色）下面突然贴一条白边，
            // 和「考试详情」那一页的 AppCard 不是一种语言。改成卡片。
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.md,
                AppSpace.lg,
                AppSpace.sm,
              ),
              child: AppCard(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.md,
                  AppSpace.md,
                  AppSpace.md,
                  AppSpace.md,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            exam.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppType.body,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            <String>[
                              widget.course.name,
                              if (exam.score.isNotEmpty) '${exam.score} 分',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    AppTag(
                      exam.status,
                      color: p.successText,
                      background: p.successFaint,
                    ),
                  ],
                ),
              ),
            ),
            if (_loginRequired)
              AppNoticeBlock(
                margin: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.sm,
                  AppSpace.lg,
                  AppSpace.sm,
                ),
                tone: AppNoticeTone.warning,
                dense: true,
                message: '学习通登录状态可能已失效。若下方要求登录，请回到「我的」重新登录学习通。',
              ),
            Expanded(
              child: _loading
                  ? const Center(child: AsyncStateView(loading: true))
                  : CookieWebView(
                      url: exam.analysisUrl,
                      cookies: cookies,
                      html: _html,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoPage(BuildContext context) {
    final p = context.palette;
    final exam = widget.exam;
    final color = exam.status.contains('过期')
        ? p.textSecondary
        : exam.status.contains('已完成')
        ? p.successText
        : p.usstRedText;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('考试详情')),
      body: AppScrollList.children(
        maxContentWidth: AppContentWidth.reading,
        padding: AppSpace.listInsets,
        children: <Widget>[
          AppCard(
            child: AppDetailHeader(
              title: exam.title,
              subtitle: widget.course.name,
              tags: <Widget>[
                AppTag(
                  exam.status.isEmpty ? '—' : exam.status,
                  color: color,
                  background: color == p.successText ? p.successFaint : null,
                ),
                if (exam.score.isNotEmpty)
                  AppTag(
                    '${exam.score} 分',
                    color: p.successText,
                    background: p.successFaint,
                  ),
              ],
            ),
          ),
          if (exam.remaining.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.md),
            AppCard(
              child: Row(
                children: <Widget>[
                  Icon(
                    PhosphorIconsRegular.clock,
                    size: 16,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    exam.remaining,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          AppCard(
            child: Row(
              children: <Widget>[
                Icon(
                  PhosphorIconsRegular.info,
                  size: 16,
                  color: p.textSecondary,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    _finished
                        ? '老师还没有公布答卷，暂时看不到题目和答案。'
                        : '作答请到网页里进行，App 只做信息展示。',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          FilledButton.icon(
            onPressed: () => _openWebExam(context),
            icon: const Icon(PhosphorIconsRegular.arrowSquareOut, size: 18),
            label: const Text('去网页查看 / 参加考试'),
            style: FilledButton.styleFrom(
              backgroundColor: p.usstRed,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
      ),
    );
  }

  void _openWebExam(BuildContext context) {
    final cookies =
        ChaoxingAuth.instance.client?.jar.cookies ?? const <CasCookie>[];
    final url = ChaoxingExamDetailPage.webExamUrl(widget.course, widget.exam);
    Navigator.of(context).push(
      appRoute<void>(
        (_) => SimpleWebPage(title: '考试', url: url, cookies: cookies),
      ),
    );
  }
}
