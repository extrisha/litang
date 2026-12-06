import 'package:flutter/material.dart';

import '../app_tokens.dart';

enum AppWidthClass { compact, medium, expanded }

class AppContentWidth {
  static const double mapOverlay = 420;
  static const double form = 480;
  static const double dialog = 520;
  static const double reading = 760;
  static const double standard = 840;
  static const double wide = 920;
  static const double dashboard = 1160;
}

class AppLayout {
  static const double railBreakpoint = 720;
  static const double twoColumnBreakpoint = 920;
  static const double expandedBreakpoint = 1080;

  static AppWidthClass classForWidth(double width) {
    if (width < railBreakpoint) return AppWidthClass.compact;
    if (width < expandedBreakpoint) return AppWidthClass.medium;
    return AppWidthClass.expanded;
  }

  static AppWidthClass of(BuildContext context) =>
      classForWidth(MediaQuery.sizeOf(context).width);

  static bool isWideWidth(double width) => width >= railBreakpoint;

  static bool isWide(BuildContext context) =>
      isWideWidth(MediaQuery.sizeOf(context).width);

  static double horizontalInset(
    double availableWidth, {
    double maxContentWidth = AppContentWidth.standard,
    double minHorizontal = AppSpace.pageH,
  }) => ((availableWidth - maxContentWidth) / 2).clamp(
    minHorizontal,
    double.infinity,
  );
}

class AppCenteredContainer extends StatelessWidget {
  const AppCenteredContainer({
    super.key,
    required this.child,
    this.maxWidth = AppContentWidth.standard,
    this.padding,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final padding = this.padding;
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: padding == null
            ? child
            : Padding(padding: padding, child: child),
      ),
    );
  }
}
