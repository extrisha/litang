import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_scroll_list.dart';
import 'section_card.dart';

/// 内部模式页底部的监控日志（新的在最上面）。
class MonitorLogCard extends StatefulWidget {
  const MonitorLogCard({super.key, required this.lines});

  static const double maxVisibleHeight = 220;

  final ValueListenable<List<String>> lines;

  @override
  State<MonitorLogCard> createState() => _MonitorLogCardState();
}

class _MonitorLogCardState extends State<MonitorLogCard> {
  final AppPageScrollHandoff _handoff = AppPageScrollHandoff();

  late final AppBoundedBouncePhysics _mobilePhysics = AppBoundedBouncePhysics(
    handoff: _handoff.forwardDelta,
    flingHandoff: _handoff.forwardFling,
    onHandoffEnd: _handoff.endDrag,
  );

  late final AppBoundedBouncePhysics _desktopPhysics = AppBoundedBouncePhysics(
    handoff: _handoff.forwardDelta,
    flingHandoff: _handoff.forwardFling,
    onHandoffEnd: _handoff.endDrag,
    allowOverscroll: false,
  );

  @override
  void dispose() {
    _handoff.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    _handoff.attach(pageScrollableOf(context));
    return ValueListenableBuilder<List<String>>(
      valueListenable: widget.lines,
      builder: (context, items, _) {
        return SectionCard(
          title: '日志',
          children: <Widget>[
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.xs,
                  AppSpace.lg,
                  AppSpace.md,
                ),
                child: Text(
                  '还没有记录。',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxHeight: MonitorLogCard.maxVisibleHeight,
                ),
                child: AppScrollList(
                  shrinkWrap: true,
                  dragStartBehavior: DragStartBehavior.down,
                  physics: AppMotion.isDesktop
                      ? _desktopPhysics
                      : _mobilePhysics,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    0,
                    AppSpace.lg,
                    AppSpace.sm,
                  ),
                  separator: const SizedBox.shrink(),
                  itemCount: items.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
                    child: Text(
                      items[index],
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
