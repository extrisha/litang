import 'package:flutter/material.dart';

import '../../app_tokens.dart';
import '../../data/app_exception.dart';
import '../../data/auth/cas_client.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/chaoxing/chaoxing_auth.dart';
import '../../data/chaoxing/chaoxing_client.dart';
import '../../data/geo/radar_location.dart';
import '../../data/lms/radar_target.dart';
import '../../services/ext/ext_host.dart';
import '../../data/lms/rollcall_api.dart';
import '../../data/lms/todo_api.dart';
import '../../data/lms/tronclass_auth.dart';
import '../../data/sign/sign_target.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_tile.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/auth_gate.dart';
import '../chaoxing_homework_page.dart';
import '../chaoxing_location_sign_page.dart';
import '../chaoxing_photo_sign_page.dart';
import '../homework_page.dart';
import '../qr_scan_page.dart';
import '../simple_web_page.dart';
import '../tron_exam_detail_page.dart';
import 'widgets/sign_number_dialog.dart';

/// 「校园服务」页里的**用户动作**：签到、打开网页端、跳转作业/课程。
///
/// 这些流程原来写在 `_LifePageState` 里，各 30~60 行，合计占了整页的三分之一。
/// 它们和小节的数据无关——不改列表内容，只做「调接口 → 提示 → 让页面重新拉一次」，
/// 所以收成一个独立对象：页面注入「忙状态」与「重新拉取」几个回调，其余
/// （弹层、提示、导航）自己处理完。
///
/// 为什么不直接做成 `ChangeNotifier`：这些流程的每一步都要 `context`（弹层、
/// 扫二维码、跳页面），搬进纯数据对象就得把 `Navigator` 和 `showAppSheet`
/// 再包一层，反而更绕。这里只要 `BuildContext` + 三个回调。
class LifeActions {
  LifeActions({
    required this.context,
    required this.setBusy,
    required this.refresh,
    required this.refreshChaoxing,
    required this.setChaoxingBusy,
  });

  /// 页面的 context（用于弹层/提示/导航；用 `context.mounted` 判断存活）
  final BuildContext context;

  /// 一网畅学/教务侧的「整页忙」（签到按钮转圈那个）
  final void Function(bool busy) setBusy;

  /// 签到成功后重新拉一遍列表
  final Future<void> Function() refresh;

  /// 学习通签到成功后重新拉学习通数据
  final Future<void> Function() refreshChaoxing;

  /// 学习通侧的忙状态。
  ///
  /// 注意它**不触发重建**（页面那边只是给字段赋值，和原实现一致）：
  /// 学习通签到是几秒的事，中途刷列表反而让人以为点了别的。
  final void Function(bool busy) setChaoxingBusy;

  // ---------------------------------------------------------------------------
  // 签到分发
  // ---------------------------------------------------------------------------

  /// 按 [SignTarget] 的类型分发到对应的签到通道。
  Future<void> dispatchSign(SignTarget target) async {
    switch (target) {
      case LmsSignTarget(:final rollcall):
        switch (target.kind) {
          case SignKind.selfRegistration:
            return signBySelfRegistration(rollcall);
          case SignKind.number:
            return signByNumber(rollcall);
          case SignKind.radar:
            return signByRadar(rollcall);
          case SignKind.qr:
            return signByQr(rollcall);
          case SignKind.photo:
          case SignKind.unknown:
            // 服务端没给出类型时不再直接跳网页，给用户自己选一次
            return chooseSignMethod(rollcall);
        }
      case ChaoxingSignTarget(:final activity):
        switch (target.kind) {
          case SignKind.qr:
            return signChaoxingByQr(activity);
          case SignKind.number:
            return signChaoxingByCode(activity);
          case SignKind.photo:
          case SignKind.radar:
          case SignKind.selfRegistration:
          case SignKind.unknown:
            return openChaoxingSignPage(activity);
        }
    }
  }

  /// 服务端没给出签到类型时的兜底：让用户选口令还是扫码。
  Future<void> chooseSignMethod(Rollcall rollcall) async {
    final picked = await showAppSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: AppSpace.sm),
            AppTile(
              icon: Icons.pin_outlined,
              title: '输入数字口令',
              onTap: () => Navigator.pop(sheetContext, 'number'),
            ),
            const AppInsetDivider(indent: AppSpace.lg),
            AppTile(
              icon: Icons.qr_code_scanner,
              title: '扫二维码',
              onTap: () => Navigator.pop(sheetContext, 'qr'),
            ),
            const AppInsetDivider(indent: AppSpace.lg),
            AppTile(
              icon: Icons.open_in_new,
              title: '打开一网畅学网页',
              onTap: () => Navigator.pop(sheetContext, 'web'),
            ),
            const SizedBox(height: AppSpace.sm),
          ],
        ),
      ),
    );
    if (!context.mounted || picked == null) return;
    if (picked == 'number') {
      await signByNumber(rollcall);
    } else if (picked == 'qr') {
      await signByQr(rollcall);
    } else if (picked == 'web') {
      await openLms();
    }
  }

  /// 自主签到：官方接口发空 `{}` 就行，不需要口令/坐标/二维码。
  Future<void> signBySelfRegistration(Rollcall rollcall) async {
    final client = JwglAuth.instance.client;
    if (client == null) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    setBusy(true);
    var success = false;
    try {
      final SignResult result;
      try {
        result = await RollcallApi(client).answerSelfRegistration(rollcall);
      } catch (_) {
        if (context.mounted) _toast('签到请求失败，请稍后重试');
        return;
      }
      success = result.success;
      if (context.mounted) {
        _toast(result.success ? '已自主签到' : (result.message ?? '自主签到失败'));
      }
    } finally {
      if (context.mounted) setBusy(false);
    }
    if (success && context.mounted) await refresh();
  }

  /// 数字口令签到：输入老师给的口令后直接提交。
  Future<void> signByNumber(Rollcall rollcall) async {
    final client = JwglAuth.instance.client;
    if (client == null) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    // controller 由 dialog 组件自己持有并释放：在这里 `showDialog` 返回后
    // 立刻 dispose，会和 dialog 的退场动画抢 TextField，偶发
    // 「TextEditingController used after being disposed」。
    final input = await showAppDialog<String>(
      context: context,
      builder: (_) => SignNumberDialog(courseName: rollcall.courseName),
    );
    if (input == null || input.isEmpty || !context.mounted) return;
    setBusy(true);
    var success = false;
    try {
      final result = await RollcallApi(client).answerNumber(rollcall, input);
      success = result.success;
      if (context.mounted) {
        _toast(result.success ? '签到成功' : (result.message ?? '签到失败'));
      }
    } catch (_) {
      if (context.mounted) _toast('签到请求失败，请稍后重试');
    } finally {
      if (context.mounted) setBusy(false);
    }
    if (success && context.mounted) await refresh();
  }

  /// 扫码签到：把扫到的二维码内容提交给一网畅学。
  Future<void> signByQr(Rollcall rollcall) async {
    final client = JwglAuth.instance.client;
    if (client == null) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    final raw = await Navigator.of(context)
        .push<String>(appRoute<String>((_) => const QrScanPage()));
    if (raw == null || raw.isEmpty || !context.mounted) return;
    setBusy(true);
    var success = false;
    try {
      final result = await RollcallApi(client).answerQr(rollcall, raw);
      success = result.success;
      if (context.mounted) {
        _toast(result.success ? '签到成功' : (result.message ?? '签到失败'));
      }
    } catch (_) {
      if (context.mounted) _toast('签到请求失败，请稍后重试');
    } finally {
      if (context.mounted) setBusy(false);
    }
    if (success && context.mounted) await refresh();
  }

  /// 雷达签到。
  ///
  /// 默认使用本机室内 GPS（WGS-84 转 GCJ-02）上报；若已启用声明
  /// `rollcall.resolveLocation` 钩子的扩展，则优先询问扩展。
  Future<void> signByRadar(Rollcall rollcall) async {
    final client = JwglAuth.instance.client;
    if (client == null) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    setBusy(true);
    var success = false;
    try {
      RadarTarget? target;
      final hooked = await ExtHost.instance.invokeHook(
        'rollcall.resolveLocation',
        <String, dynamic>{
          'rollcallId': rollcall.id,
          'courseName': rollcall.courseName,
          'classroom': rollcall.classroom,
          'latitude': rollcall.latitude,
          'longitude': rollcall.longitude,
          'scope': rollcall.scope,
        },
      );
      final hookLat = (hooked?['latitude'] as num?)?.toDouble();
      final hookLng = (hooked?['longitude'] as num?)?.toDouble();
      if (hookLat != null &&
          hookLng != null &&
          hookLat.isFinite &&
          hookLng.isFinite &&
          hookLat >= -90 &&
          hookLat <= 90 &&
          hookLng >= -180 &&
          hookLng <= 180) {
        final hookAcc = (hooked?['accuracy'] as num?)?.toDouble();
        target = RadarTarget(
          latitude: hookLat,
          longitude: hookLng,
          accuracy: (hookAcc != null && hookAcc.isFinite && hookAcc > 0)
              ? hookAcc
              : kRadarDefaultAccuracy,
          label: '${hooked?['label'] ?? ''}'.trim(),
        );
      }

      if (target == null) {
        final device = await _deviceRadarLocation();
        if (device == null) {
          // 定位失败已经提示过；这里把忙状态交回给 finally
          return;
        }
        target = resolveDeviceRadarTarget(device);
      }
      if (target == null) {
        _toast('定位失败：没能确定签到位置，请到教室后重试');
        return;
      }
      final SignResult result;
      try {
        result = await RollcallApi(client).reportRadarPosition(
          rollcall,
          target.latitude,
          target.longitude,
          accuracy: target.accuracy,
        );
      } catch (_) {
        if (context.mounted) _toast('签到请求失败，请稍后重试');
        return;
      }
      success = result.success;
      if (context.mounted) {
        final basis = target.label.isEmpty ? '' : '（${target.label}）';
        _toast(result.success ? '雷达签到已上报$basis' : (result.message ?? '雷达签到失败'));
      }
    } finally {
      if (context.mounted) setBusy(false);
    }
    if (success && context.mounted) await refresh();
  }

  /// 学习通签到码签到（`otherId == '5'`）：无验证码/人脸时用原生口令框提交，
  /// 否则回退网页签。
  Future<void> signChaoxingByCode(ChaoxingActivity activity) async {
    final client = ChaoxingAuth.instance.client;
    if (client == null) {
      _toast(AuthGate.chaoxing.message);
      return;
    }
    setChaoxingBusy(true);
    ChaoxingSignDetail? detail;
    try {
      detail = await client.fetchSignDetail(activity.id);
    } finally {
      if (context.mounted) setChaoxingBusy(false);
    }
    if (!context.mounted) return;
    if (detail != null && !detail.supportsNativeBase) {
      await _pushChaoxingWeb(activity, client);
      return;
    }
    final code = await showAppDialog<String>(
      context: context,
      builder: (_) => SignNumberDialog(
        courseName: activity.courseName,
        length: (detail != null && detail.numberCount > 0)
            ? detail.numberCount
            : 0,
      ),
    );
    if (code == null || code.isEmpty || !context.mounted) return;
    setChaoxingBusy(true);
    var signed = false;
    try {
      final result = await client.submitGeneralSign(
        activeId: activity.id,
        signCode: code,
      );
      signed = result.success;
      if (context.mounted) _toast(result.message);
    } catch (e) {
      debugPrint('[sign] 学习通签到码签到失败: $e');
      if (context.mounted) {
        _toast(AppException.messageOf(e, fallback: '签到请求失败，请检查网络后重试'));
      }
    } finally {
      if (context.mounted) setChaoxingBusy(false);
    }
    if (signed && context.mounted) await refreshChaoxing();
  }

  /// 学习通签到分流：`otherId == '0'` / `'4'` 先查详情，能走原生就直接签到、
  /// 进拍照页或进位置页；带验证码/人脸或手势等形态则回退到学习通网页。
  Future<void> openChaoxingSignPage(ChaoxingActivity activity) async {
    final client = ChaoxingAuth.instance.client;
    if (client == null) {
      _toast(AuthGate.chaoxing.message);
      return;
    }
    final signUrl = chaoxingSignPageUrl(activity, client);

    if (activity.otherId == '0' || activity.otherId == '4') {
      setChaoxingBusy(true);
      ChaoxingSignDetail? detail;
      try {
        detail = await client.fetchSignDetail(activity.id);
      } finally {
        if (context.mounted) setChaoxingBusy(false);
      }
      if (!context.mounted) return;
      if (detail != null && detail.supportsNativeBase) {
        final needLocation = activity.otherId == '4' || detail.openAddress;
        if (needLocation && !detail.ifPhoto) {
          final signed = await Navigator.of(context).push<bool>(
            appRoute<bool>(
              (_) => ChaoxingLocationSignPage(
                activity: activity,
                client: client,
                detail: detail!,
                fallbackUrl: signUrl,
              ),
            ),
          );
          if (signed == true && context.mounted) await refreshChaoxing();
          return;
        }
        if (detail.ifPhoto && !needLocation) {
          final signed = await Navigator.of(context).push<bool>(
            appRoute<bool>(
              (_) => ChaoxingPhotoSignPage(
                activity: activity,
                client: client,
                fallbackUrl: signUrl,
              ),
            ),
          );
          if (signed == true && context.mounted) await refreshChaoxing();
          return;
        }
        if (!detail.ifPhoto && !needLocation) {
          setChaoxingBusy(true);
          var signed = false;
          try {
            final result = await client.submitGeneralSign(
              activeId: activity.id,
            );
            signed = result.success;
            if (context.mounted) _toast(result.message);
          } catch (e) {
            debugPrint('[sign] 学习通普通签到失败: $e');
            if (context.mounted) {
              _toast(AppException.messageOf(e, fallback: '签到请求失败，请检查网络后重试'));
            }
          } finally {
            if (context.mounted) setChaoxingBusy(false);
          }
          if (signed && context.mounted) await refreshChaoxing();
          return;
        }
      }
    }

    await _pushChaoxingWeb(activity, client);
  }

  Future<void> _pushChaoxingWeb(
    ChaoxingActivity activity,
    ChaoxingClient client,
  ) async {
    final signUrl = chaoxingSignPageUrl(activity, client);
    await Navigator.of(context).push(
      appRoute<void>(
        (_) => SimpleWebPage(
          title: '${activity.courseName} · 签到',
          url: signUrl,
          cookies: client.jar.cookies,
        ),
      ),
    );
    if (context.mounted) await refreshChaoxing();
  }

  /// 学习通签到页地址。
  ///
  /// 优先用活动列表返回的 `url`——官方客户端就是把这个地址交给 WebView。
  /// 之前自己拼 `widget/sign/e?id=..&c=<活动ID>` 是错的：二维码里的 `c` 是
  /// 每 10 秒轮换的校验值，不是活动 id，拼出来必然打不开或提示已失效。
  String chaoxingSignPageUrl(ChaoxingActivity activity, ChaoxingClient client) {
    final raw = activity.url.trim();
    if (raw.isNotEmpty) {
      final uri = Uri.tryParse(raw);
      if (uri != null) {
        if (uri.hasScheme) return raw;
        return Uri.parse('https://mobilelearn.chaoxing.com/')
            .resolve(raw)
            .toString();
      }
    }

    String cookie(String name) {
      for (final item in client.jar.cookies) {
        if (item.name == name && item.value.isNotEmpty) return item.value;
      }
      return '';
    }

    final uid = cookie('_uid').isNotEmpty ? cookie('_uid') : cookie('UID');
    final fid = cookie('fid');
    return Uri.parse('https://mobilelearn.chaoxing.com/newsign/preSign')
        .replace(
          queryParameters: <String, String>{
            'general': '1',
            'sys': '1',
            'ls': '1',
            'appType': '15',
            'tid': '',
            'ut': 's',
            'activePrimaryId': activity.id,
            'courseId': activity.courseId,
            'classId': activity.classId,
            if (uid.isNotEmpty) 'uid': uid,
            if (fid.isNotEmpty) 'fid': fid,
          },
        )
        .toString();
  }

  /// 学习通扫码签到：扫老师屏幕上的二维码，用它自带的 id/enc 直接完成签到。
  ///
  /// 和一网畅学的签到是两套系统：一网畅学要 POST 到 RollcallApi，
  /// 学习通则是「GET 那个二维码地址」本身就算签到（详见
  /// `ChaoxingClient.signByQr`）。
  Future<void> signChaoxingByQr(ChaoxingActivity activity) async {
    final client = ChaoxingAuth.instance.client;
    if (client == null) {
      _toast(AuthGate.chaoxing.message);
      return;
    }
    final raw = await Navigator.of(context)
        .push<String>(appRoute<String>((_) => const QrScanPage()));
    if (raw == null || raw.isEmpty || !context.mounted) return;
    setChaoxingBusy(true);
    var signed = false;
    try {
      final result = await client.signByQr(raw);
      signed = result.success;
      if (context.mounted) _toast(result.message);
    } catch (e) {
      debugPrint('[sign] 学习通签到码签到失败: $e');
      if (context.mounted) {
        _toast(AppException.messageOf(e, fallback: '签到请求失败，请检查网络后重试'));
      }
    } finally {
      if (context.mounted) setChaoxingBusy(false);
    }
    if (signed && context.mounted) await refreshChaoxing();
  }

  /// 取本机定位（WGS-84）；失败时提示（必要时跳系统设置）并返回 null。
  Future<DeviceLocation?> _deviceRadarLocation() async {
    final result = await RadarLocationService.instance.locate();
    if (result.ok) return result.location;
    if (context.mounted && result.message != null) _toast(result.message!);
    return null;
  }

  // ---------------------------------------------------------------------------
  // 打开别处
  // ---------------------------------------------------------------------------

  /// 打开一条待办：考试/测验进考试详情，其余进作业详情。
  Future<void> openTodo(LmsTodo todo) async {
    if (todo.type == 'exam' || todo.type == 'quiz') {
      await Navigator.of(context).push(
        appRoute<void>(
          (_) => TronExamDetailPage(
            courseId: todo.courseId.toString(),
            examId: todo.id,
            courseName: todo.courseName,
          ),
        ),
      );
      return;
    }
    await Navigator.of(context)
        .push(appRoute<void>((_) => HomeworkPage(todo: todo)));
  }

  /// 打开学习通作业详情。
  void openCxWork(ChaoxingWork work) {
    Navigator.of(context)
        .push(appRoute<void>((_) => ChaoxingHomeworkPage(work: work)));
  }

  /// 打开一网畅学网页端（带合并后的 cookies）
  Future<void> openLms() async {
    final List<CasCookie> cookies = await TronclassAuth.instance
        .getMergedCookies();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      appRoute<void>(
        (_) => SimpleWebPage(
          title: '一网畅学',
          url: 'https://1906.usst.edu.cn/user/index',
          cookies: cookies,
        ),
      ),
    );
  }

  void _toast(String message) {
    if (context.mounted) AppToast.show(context, message);
  }
}
