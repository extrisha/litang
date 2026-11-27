import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../widgets/app_alert.dart';
import '../../../widgets/app_pressable.dart';

/// 输入数字口令的对话框。
///
/// 默认 [length] = 4，采用四格验证码样式，输满自动提交；
/// 传入 `length <= 0` 时退回普通输入框（用于长度不固定的学习通签到码）。
class SignNumberDialog extends StatefulWidget {
  const SignNumberDialog({
    super.key,
    required this.courseName,
    this.length = 4,
  });

  final String courseName;
  final int length;

  @override
  State<SignNumberDialog> createState() => SignNumberDialogState();
}

class SignNumberDialogState extends State<SignNumberDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _submitted = false;
  String? _errorText;

  bool get _useOtpBoxes => widget.length > 0 && widget.length <= 6;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _errorText = null);
    if (_useOtpBoxes && value.length == widget.length) {
      _submit();
    }
  }

  void _submit() {
    if (_submitted) return;
    final text = _controller.text.trim();
    if (_useOtpBoxes && text.length < widget.length) {
      setState(() => _errorText = '请输入完整 ${widget.length} 位口令');
      _focusNode.requestFocus();
      return;
    }
    _submitted = true;
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AppAlertDialog<String>(
      title: '${widget.courseName} · 数字口令',
      width: 290,
      body: _useOtpBoxes ? _buildOtpBody(context) : _buildPlainBody(),
      actions: <AppAlertAction<String>>[
        const AppAlertAction<String>(label: '取消'),
        AppAlertAction<String>(label: '签到', dismiss: false, onPressed: _submit),
      ],
    );
  }

  Widget _buildPlainBody() {
    return TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      onSubmitted: (_) => _submit(),
      decoration: const InputDecoration(
        hintText: '输入老师给出的签到口令',
        border: OutlineInputBorder(),
      ),
    );
  }

  Widget _buildOtpBody(BuildContext context) {
    final p = context.palette;
    final text = _controller.text;
    final count = widget.length;

    return AppPressable(
      highlight: false,
      focusable: false,
      onTap: () => _focusNode.requestFocus(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Stack(
            alignment: Alignment.center,
            children: <Widget>[
              // 单个隐藏输入框统一接管焦点、退格与整段粘贴，避免多框切焦点抖动
              SizedBox(
                width: 1,
                height: 1,
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    autofocus: true,
                    enableInteractiveSelection: false,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(count),
                    ],
                    onChanged: _onChanged,
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List<Widget>.generate(count, (index) {
                  final hasChar = index < text.length;
                  final isCurrent =
                      index == text.length ||
                      (text.length == count && index == count - 1);
                  final digitFontSize = count <= 4
                      ? AppType.title2
                      : AppType.title3;
                  return Container(
                    width: count <= 4 ? 48 : 38,
                    height: count <= 4 ? 54 : 46,
                    margin: EdgeInsets.symmetric(
                      horizontal: count <= 4 ? AppSpace.xs : AppSpace.xxs,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: isCurrent
                            ? p.usstRed
                            : hasChar
                            ? p.textSecondary
                            : p.divider,
                        width: isCurrent ? 1.8 : 1,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpace.xs),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          hasChar ? text[index] : '',
                          style: TextStyle(
                            fontSize: digitFontSize,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                            height: AppType.lineSingle,
                            fontFeatures: AppType.numeric,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
          if (_errorText != null) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Text(
              _errorText!,
              style: TextStyle(fontSize: AppType.caption1, color: p.danger),
            ),
          ],
        ],
      ),
    );
  }
}
