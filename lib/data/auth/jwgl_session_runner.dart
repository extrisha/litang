import '../app_exception.dart';
import '../async_controller.dart';
import 'cas_client.dart';
import 'jwgl_auth.dart';

/// 教务单数据页（成绩 / 排名 / 学业进度）的「缓存预填 + 会话恢复 + 静默刷新」引导。
///
/// 避免每个教务页都抄一遍：先 `seed` 缓存 → `auth.restore()` → 校验 `ensureSession()`
/// → `stillValid` 按学号防串号。
class JwglSessionRunner {
  JwglSessionRunner._();

  static Future<bool> bootstrap<T extends Object>(
    AsyncController<T> controller, {
    required Future<T?> Function() loadCache,
    required Future<T> Function(CasClient client) fetch,
    required bool Function() isMounted,
    required void Function() onAuthRestored,
    JwglAuth? auth,
    String expiredMessage = '教务系统登录已失效，请重新登录',
  }) async {
    await controller.hydrate(loadCache);
    final jwgl = auth ?? JwglAuth.instance;
    if (!jwgl.isLoggedIn) {
      await jwgl.restore();
      if (!isMounted()) return false;
      onAuthRestored();
    }
    if (!jwgl.isLoggedIn) return false;
    return refresh(
      controller,
      fetch: fetch,
      silent: true,
      auth: jwgl,
      expiredMessage: expiredMessage,
    );
  }

  static Future<bool> refresh<T extends Object>(
    AsyncController<T> controller, {
    required Future<T> Function(CasClient client) fetch,
    bool silent = false,
    void Function(String message)? onUnauthenticated,
    void Function(String message)? onFailure,
    JwglAuth? auth,
    String unauthenticatedMessage = '请先登录教务系统',
    String expiredMessage = '教务系统登录已失效，请重新登录',
  }) async {
    final jwgl = auth ?? JwglAuth.instance;
    if (!jwgl.isLoggedIn) {
      if (!silent) onUnauthenticated?.call(unauthenticatedMessage);
      return false;
    }
    final username = jwgl.studentId;
    final generation = jwgl.generation;
    var requestClient = jwgl.client;
    return controller.run(
      () async {
        if (!await jwgl.ensureSession() || jwgl.client == null) {
          throw AppException(AppFailure.auth, expiredMessage);
        }
        if (jwgl.generation != generation || jwgl.studentId != username) {
          throw AppException(AppFailure.auth, expiredMessage);
        }
        requestClient = jwgl.client;
        return fetch(requestClient!);
      },
      onFailure: silent ? null : onFailure,
      stillValid: () =>
          jwgl.studentId == username &&
          jwgl.generation == generation &&
          identical(jwgl.client, requestClient),
    );
  }
}
