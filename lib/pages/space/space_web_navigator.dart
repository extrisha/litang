import 'package:flutter/material.dart';

import '../../data/auth/cas_client.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/date_format.dart';
import '../../data/jwc/space_booking_api.dart';
import '../../data/jwc/space_web_url.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/blocking_progress.dart';
import '../simple_web_page.dart';

/// 免密跳转空间预约官方网页端（列表页与房间详情页共用）。
Future<void> openSpaceWebBooking(
  BuildContext context, {
  required SpaceBookingApi? api,
  required DateTime date,
  SpaceRoom? room,
}) async {
  final code = api == null
      ? null
      : await runWithBlockingProgress<String?>(
          context,
          '正在同步免密凭据...',
          () => api.acquireFreshAuthCode(
            redirectPath: room != null ? '/mStudent/room' : '/mStudent/index',
          ),
        );

  // 授权码已解码，必须重新做百分号编码（含 '+'、'/'、'='）
  final webUrl = room != null
      ? SpaceWebUrl.room(roomId: room.id, date: DateFmt.ymd(date), code: code)
      : SpaceWebUrl.index(code: code);

  final cookies = JwglAuth.instance.client?.jar.cookies ?? const <CasCookie>[];

  if (!context.mounted) return;
  await Navigator.of(context).push(
    appRoute<void>(
      (_) => SimpleWebPage(
        title: room != null ? '网页端预约 · ${room.name}' : '图书馆空间预约',
        url: webUrl,
        cookies: cookies,
      ),
    ),
  );
}
