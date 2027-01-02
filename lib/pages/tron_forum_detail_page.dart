import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_choice_chip.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/app_exception.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/lms/exam_forum_api.dart';
import '../data/lms/tronclass_auth.dart';
import '../data/request_guard.dart';
import 'tron_forum_post_page.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_scroll_list.dart';

/// 一网畅学讨论详情：问题 + 发言列表（可排序、可只看自己）+ 右下角发言。
class TronForumDetailPage extends StatefulWidget {
  const TronForumDetailPage({
    super.key,
    required this.courseId,
    required this.activityId,
    required this.title,
    required this.description,
    required this.courseName,
  });

  final String courseId;
  final String activityId;

  /// 讨论的问题标题（活动标题）。
  final String title;

  /// 讨论的问题正文。
  final String description;
  final String courseName;

  @override
  State<TronForumDetailPage> createState() => _TronForumDetailPageState();
}

class _TronForumDetailPageState extends State<TronForumDetailPage> {
  final RequestGuard _guard = RequestGuard();
  List<TronForumTopic>? _topics;
  String? _error;
  String _uid = '';
  bool _newestFirst = true;
  bool _onlyMine = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _guard.invalidate();
    super.dispose();
  }

  Future<void> _load() async {
    final token = _guard.begin();
    setState(() => _error = null);
    try {
      await TronclassAuth.instance.ensureLoggedIn();
      if (!mounted || !_guard.isCurrent(token)) return;
      final client = JwglAuth.instance.client;
      if (client == null) {
        if (_topics != null) {
          AppToast.show(context, AuthGate.jwgl.message);
        } else {
          setState(() => _error = AuthGate.jwgl.message);
        }
        return;
      }
      final api = TronExamForumApi(client);
      if (_uid.isEmpty) {
        final uid = await api.currentUserId();
        if (!mounted || !_guard.isCurrent(token)) return;
        _uid = uid;
      }
      final topics = await api.fetchForumTopics(widget.activityId);
      if (mounted && _guard.isCurrent(token)) {
        setState(() => _topics = topics);
      }
    } catch (e) {
      if (!mounted || !_guard.isCurrent(token)) return;
      final msg = e is AppException ? e.message : '讨论加载失败，请稍后重试';
      if (_topics != null) {
        AppToast.show(context, msg);
      } else {
        // 数据层给的是人话（登录失效 / 网络 / 解析），别在这里压成一句
        setState(() => _error = msg);
      }
    }
  }

  List<TronForumTopic> get _visible {
    final list = (_topics ?? const <TronForumTopic>[])
        .where((t) => !_onlyMine || (_uid.isNotEmpty && t.authorId == _uid))
        .toList();
    list.sort(
      (a, b) => _newestFirst
          ? b.createdAt.compareTo(a.createdAt)
          : a.createdAt.compareTo(b.createdAt),
    );
    return list;
  }

  int get _mineCount => (_topics ?? const <TronForumTopic>[])
      .where((t) => _uid.isNotEmpty && t.authorId == _uid)
      .length;

  Future<void> _compose() async {
    final created = await Navigator.of(context).push<bool>(
      appRoute<bool>(
        (_) => TronForumPostPage(
          courseId: widget.courseId,
          activityId: widget.activityId,
          courseName: widget.courseName,
        ),
      ),
    );
    if (created == true && mounted) {
      await _load();
      if (mounted) {
        AppToast.show(context, '发言已发布');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final topics = _topics;
    final visible = _visible;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('讨论详情')),
      floatingActionButton: FloatingActionButton(
        onPressed: _compose,
        shape: const CircleBorder(),
        backgroundColor: p.usstRed,
        foregroundColor: Colors.white,
        tooltip: '发言',
        child: const Icon(PhosphorIconsRegular.plus),
      ),
      body: _error != null
          ? Center(
              child: AuthAwareErrorState(message: _error!, onRetry: _load),
            )
          : topics == null
          ? const Center(child: AppSpinner())
          : AppScrollList.children(
              maxContentWidth: AppContentWidth.reading,
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.md,
                AppSpace.lg,
                96,
              ),
              children: <Widget>[
                _questionCard(),
                const SizedBox(height: AppSpace.md),
                _filterBar(visible.length),
                const SizedBox(height: AppSpace.xs),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: Center(
                      child: Text(
                        _onlyMine ? '你还没有发过言' : '还没有人发言',
                        style: TextStyle(color: p.textSecondary),
                      ),
                    ),
                  )
                else
                  for (final topic in visible) ...<Widget>[
                    const SizedBox(height: AppSpace.sm),
                    _topicCard(topic),
                  ],
              ],
            ),
    );
  }

  Widget _questionCard() {
    final p = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (widget.title.isNotEmpty) ...<Widget>[
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: AppType.headline,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          Text(
            widget.description.isEmpty ? '（这个问题没有补充说明）' : widget.description,
            style: const TextStyle(
              fontSize: AppType.subhead,
              height: AppType.lineReading,
            ),
          ),
          const SizedBox(height: AppSpace.snug),
          Text(
            '共 ${_topics?.length ?? 0} 条发言 · 我 $_mineCount 条',
            style: TextStyle(
              fontSize: AppType.caption2,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterBar(int count) {
    final p = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: <Widget>[
              _chip(
                _newestFirst ? '最新在前' : '最早在前',
                icon: PhosphorIconsRegular.arrowsDownUp,
                selected: true,
                onTap: () => setState(() => _newestFirst = !_newestFirst),
              ),
              _chip(
                '仅我的发言',
                icon: PhosphorIconsRegular.user,
                selected: _onlyMine,
                onTap: () => setState(() => _onlyMine = !_onlyMine),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Text(
          '$count 条',
          style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
        ),
      ],
    );
  }

  Widget _chip(
    String label, {
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    // 和「教室与排课」「搜索页」同一套筛选胶囊几何（AppChoiceChip.filter）。
    // 这里原来是手挑 dense + radius xl，和别处的 md 差一档。
    return AppChoiceChip.filter(
      label: label,
      icon: icon,
      selected: selected,
      centered: false,
      fitLabel: false,
      onTap: onTap,
    );
  }

  Widget _topicCard(TronForumTopic topic) {
    final p = context.palette;
    final isMine = _uid.isNotEmpty && topic.authorId == _uid;
    // 卡片壳走 AppCard：这里原来手写 Container + BoxDecoration，只为了
    // 「自己是作者」时换个描边色，而内边距还写了 14（AppCard 是 16），
    // 于是这张卡和上下相邻的卡片内侧差 2px。
    return AppCard(
      borderColor: isMine ? p.redTint : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  topic.title.isEmpty ? '（无标题）' : topic.title,
                  style: const TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isMine) AppTag('我的', color: p.usstRedText),
            ],
          ),
          const SizedBox(height: AppSpace.tight),
          Text(
            topic.content,
            style: const TextStyle(
              fontSize: AppType.subhead,
              height: AppType.lineLoose,
            ),
          ),
          const SizedBox(height: AppSpace.snug),
          Row(
            children: <Widget>[
              Icon(PhosphorIconsRegular.user, size: 13, color: p.textSecondary),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: Text(
                  <String>[
                    if (topic.author.isNotEmpty) topic.author,
                    if (topic.createdAt.isNotEmpty) topic.createdAt,
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: AppType.caption2,
                    color: p.textSecondary,
                  ),
                ),
              ),
              if (topic.likeCount > 0) ...<Widget>[
                Icon(
                  PhosphorIconsRegular.heart,
                  size: 13,
                  color: p.textSecondary,
                ),
                const SizedBox(width: 3),
                Text(
                  '${topic.likeCount}',
                  style: TextStyle(
                    fontSize: AppType.caption2,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
          if (topic.replies.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.snug),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.snug,
                AppSpace.xs,
                0,
                AppSpace.xs,
              ),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: p.border, width: 2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final reply in topic.replies) ...<Widget>[
                    const SizedBox(height: AppSpace.tight),
                    Text(
                      reply.content,
                      style: const TextStyle(
                        fontSize: AppType.footnote,
                        height: AppType.lineLoose,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xxs),
                    Text(
                      <String>[
                        if (reply.author.isNotEmpty) reply.author,
                        if (reply.createdAt.isNotEmpty) reply.createdAt,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: AppType.caption2,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
