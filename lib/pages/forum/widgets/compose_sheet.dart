import 'package:flutter/material.dart';

import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_motion.dart';
import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/forum/forum_models.dart';
import '../../../data/forum/forum_repository.dart';
import '../../../widgets/app_spinner.dart';

/// 评价可选的标签。数量克制在 9 个，避免发布时变成"挑花眼"。
const List<String> kReviewTags = <String>[
  '给分优厚',
  '划重点',
  '作业适中',
  '不点名',
  '干货满满',
  '考核严格',
  '耐心细致',
  '实操多',
  '考试不难',
];

/// 发布评价 / 找搭子的表单。
///
/// 只管"什么时候提示"，真正的校验规则在 [ForumDraft.validate]（仓储同一套）。
class ComposeSheet extends StatefulWidget {
  const ComposeSheet({
    super.key,
    required this.repository,
    required this.kind,
    this.author = '我',
  });

  final ForumRepository repository;
  final ForumKind kind;
  final String author;

  @override
  State<ComposeSheet> createState() => _ComposeSheetState();
}

class _ComposeSheetState extends State<ComposeSheet> {
  final TextEditingController _course = TextEditingController();
  final TextEditingController _teacher = TextEditingController();
  final TextEditingController _body = TextEditingController();

  final Set<String> _tags = <String>{};
  double _rating = 0;
  int _slots = 3;
  bool _submitting = false;
  Map<String, String> _errors = const <String, String>{};

  bool get _isReview => widget.kind == ForumKind.review;

  @override
  void initState() {
    super.initState();
    // 输入变化时清掉该字段的旧错误，别让红字挂在那儿
    _course.addListener(_clearCourseError);
    _body.addListener(_clearBodyError);
  }

  void _clearCourseError() {
    if (_errors.containsKey('courseName')) {
      setState(
        () => _errors = Map<String, String>.from(_errors)..remove('courseName'),
      );
    }
  }

  void _clearBodyError() {
    if (_errors.containsKey('body')) {
      setState(
        () => _errors = Map<String, String>.from(_errors)..remove('body'),
      );
    }
  }

  @override
  void dispose() {
    _course.dispose();
    _teacher.dispose();
    _body.dispose();
    super.dispose();
  }

  ForumDraft get _draft => ForumDraft(
    kind: widget.kind,
    courseName: _course.text,
    body: _body.text,
    teacher: _teacher.text,
    rating: _rating,
    tags: _tags.toList(),
    slots: _slots,
    author: widget.author,
  );

  Future<void> _submit() async {
    if (_submitting) return;
    final errors = _draft.validate();
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }
    setState(() {
      _submitting = true;
      _errors = const <String, String>{};
    });
    try {
      final created = await widget.repository.publish(_draft);
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } on ForumValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _errors = e.errors;
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xl,
          AppSpace.sm,
          AppSpace.xl,
          AppSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _isReview ? '写课程点评' : '发布找搭子',
              style: TextStyle(
                fontSize: AppType.title2,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
                height: AppType.lineSnug,
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            _field(
              controller: _course,
              label: '课程名',
              hint: '如：高等数学 (上)',
              error: _errors['courseName'],
              maxLength: ForumDraft.maxCourseName,
            ),
            if (_isReview) ...<Widget>[
              const SizedBox(height: AppSpace.md),
              _field(
                controller: _teacher,
                label: '任课教师（选填）',
                hint: '如：理学院 · 张老师',
                maxLength: 20,
              ),
              const SizedBox(height: AppSpace.lg),
              Text(
                '打分',
                style: TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  height: AppType.lineSnug,
                ),
              ),
              const SizedBox(height: AppSpace.sm),
              _ratingPicker(),
              if (_errors['rating'] != null) ...<Widget>[
                const SizedBox(height: AppSpace.xs),
                _errorText(_errors['rating']!),
              ],
              const SizedBox(height: AppSpace.lg),
              Row(
                children: <Widget>[
                  Text(
                    '标签',
                    style: TextStyle(
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                      height: AppType.lineSnug,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    '最多 ${ForumDraft.maxTags} 个',
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.sm),
              _tagPicker(),
            ] else ...<Widget>[
              const SizedBox(height: AppSpace.lg),
              Text(
                '队伍人数',
                style: TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  height: AppType.lineSnug,
                ),
              ),
              const SizedBox(height: AppSpace.sm),
              _slotsPicker(),
            ],
            const SizedBox(height: AppSpace.lg),
            _field(
              controller: _body,
              label: _isReview ? '具体评价' : '想找什么样的搭子',
              error: _errors['body'],
              maxLength: ForumDraft.maxBody,
              minLines: 4,
              maxLines: 8,
            ),
            const SizedBox(height: AppSpace.lg),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _submitting ? null : _submit,
                    style: FilledButton.styleFrom(backgroundColor: p.usstRed),
                    child: _submitting
                        ? const AppSpinner(radius: 8, color: Colors.white)
                        : Text(_isReview ? '发布点评' : '发布'),
                  ),
                ),
              ],
            ),
            SizedBox(
              height: MediaQuery.paddingOf(context).bottom + AppSpace.sm,
            ),
          ],
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? hint,
    String? error,
    int maxLength = 200,
    int minLines = 1,
    int? maxLines = 1,
  }) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: AppType.body,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
            height: AppType.lineSnug,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        TextField(
          controller: controller,
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          style: const TextStyle(fontSize: AppType.body),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: AppType.body, color: p.textMuted),
            isDense: true,
            filled: true,
            fillColor: p.surfaceSubtle,
            counterStyle: TextStyle(
              fontSize: AppType.caption2,
              color: p.textMuted,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.md,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              borderSide: BorderSide(
                color: error == null ? p.border : p.dangerBorder,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              borderSide: BorderSide(color: p.usstRed),
            ),
          ),
        ),
        if (error != null) _errorText(error),
      ],
    );
  }

  Widget _errorText(String message) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xs),
      child: Text(
        message,
        style: TextStyle(fontSize: AppType.caption1, color: p.danger),
      ),
    );
  }

  Widget _ratingPicker() {
    final p = context.palette;
    return Row(
      children: <Widget>[
        for (var i = 1; i <= 5; i++)
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: () => setState(() {
              _rating = i.toDouble();
              _errors = Map<String, String>.from(_errors)..remove('rating');
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.xs,
                vertical: AppSpace.xxs,
              ),
              child: Icon(
                i <= _rating ? Icons.star_rounded : Icons.star_border_rounded,
                size: 30,
                color: i <= _rating ? p.warning : p.borderStrong,
              ),
            ),
          ),
        const SizedBox(width: AppSpace.sm),
        Text(
          _rating <= 0 ? '未打分' : _rating.toStringAsFixed(1),
          style: TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
            color: _rating <= 0 ? p.textMuted : p.warningText,
          ),
        ),
      ],
    );
  }

  Widget _tagPicker() {
    return Wrap(
      spacing: AppRadius.xs,
      runSpacing: AppRadius.xs,
      children: <Widget>[
        for (final tag in kReviewTags)
          AppPressable(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            onTap: () => setState(() {
              if (_tags.contains(tag)) {
                _tags.remove(tag);
              } else if (_tags.length < ForumDraft.maxTags) {
                _tags.add(tag);
              }
            }),
            child: TagChoice(label: tag, selected: _tags.contains(tag)),
          ),
      ],
    );
  }

  Widget _slotsPicker() {
    return Wrap(
      spacing: AppRadius.xs,
      children: <Widget>[
        for (var n = 2; n <= 6; n++)
          AppPressable(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            onTap: () => setState(() => _slots = n),
            child: TagChoice(label: '$n 人', selected: _slots == n),
          ),
      ],
    );
  }
}

/// 可点选的 pill（表单里的标签 / 人数）
class TagChoice extends StatelessWidget {
  const TagChoice({super.key, required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedContainer(
      duration: AppMotion.of(context, AppMotion.quick),
      curve: AppMotion.standard,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: selected ? p.redTint : p.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: selected ? p.usstRed : p.border),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppType.caption1,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? p.usstRed : p.textSecondary,
        ),
      ),
    );
  }
}
