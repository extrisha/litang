import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../services/webview_env.dart';
import '../auth/cas_client.dart';

/// 内嵌 WebView 的 Cookie 读写与清理桥接（Android / iOS / Windows 统一走 `flutter_inappwebview`）。
class WebCookieBridge {
  WebCookieBridge._();

  /// 学习通的会话 cookie 挂在 `.chaoxing.com` 上，这几个域走一遍基本能全拿到。
  static const List<String> chaoxingUrls = <String>[
    'https://i.chaoxing.com/',
    'https://passport2.chaoxing.com/',
    'https://mooc1.chaoxing.com/',
    'https://mooc2-ans.chaoxing.com/',
  ];

  /// 读 cookie；读不到就是空列表（不抛异常，让调用方自己决定怎么提示）。
  static Future<List<CasCookie>> read({List<String>? urls}) async {
    if (!await AppWebViewEnv.ensureInitialized()) {
      return const <CasCookie>[];
    }
    final targets = urls ?? chaoxingUrls;
    try {
      final manager = AppWebViewEnv.cookieManager();
      final sources = <({String url, List<Cookie> cookies})>[];
      for (final target in targets) {
        final cookies = await manager.getCookies(url: WebUri(target));
        sources.add((url: target, cookies: cookies));
      }
      return normalizeAndDedupe(sources);
    } catch (e) {
      debugPrint('[web_cookies] 读取 cookie 失败: $e');
      return const <CasCookie>[];
    }
  }

  /// 保留 WebView 的真实作用域，只合并同名、同域、同路径的 cookie。
  @visibleForTesting
  static List<CasCookie> normalizeAndDedupe(
    List<({String url, List<Cookie> cookies})> sources,
  ) {
    final out = <(String, String, String), CasCookie>{};
    final now = DateTime.now();
    final realDomains = <(String, String, String)>{};
    final domainPattern = RegExp(
      r'^\.?[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*$',
    );
    for (final source in sources) {
      for (final c in source.cookies) {
        final name = c.name.trim();
        if (name.isEmpty) continue;
        final expiresDate = c.expiresDate;
        final expiresAt = expiresDate != null && expiresDate > 0
            ? DateTime.fromMillisecondsSinceEpoch(expiresDate, isUtc: true)
            : null;
        if (expiresAt != null && !expiresAt.isAfter(now)) continue;
        final rawDomain = c.domain?.trim().toLowerCase() ?? '';
        final domain = rawDomain.isEmpty ? cookieDomain(source.url) : rawDomain;
        if (domain.length > 254 || !domainPattern.hasMatch(domain)) continue;
        final rawPath = c.path ?? '';
        final path = rawPath.startsWith('/') ? rawPath : '/';
        final bare = domain.startsWith('.') ? domain.substring(1) : domain;
        final key = (name, bare, path);
        // 相同作用域优先使用真实 domain，避免先读到的回退值抢占元数据。
        if (out.containsKey(key) &&
            (rawDomain.isEmpty || realDomains.contains(key))) {
          continue;
        }
        out[key] = CasCookie(
          name: name,
          value: '${c.value ?? ''}',
          domain: domain,
          path: path,
          secure: c.isSecure == true,
          expiresAt: expiresAt,
        );
        if (rawDomain.isNotEmpty) realDomains.add(key);
      }
    }
    return out.values.toList();
  }

  /// 退出登录时清 WebView 的会话：**cookie + localStorage/sessionStorage**。
  ///
  /// 只清 cookie 会漏：上理体育（ydmap）把登录 token 放在 `window.localStorage`
  /// 里（`fe.put` 走 localStorage，JSON 编码），换账号后不清就是上一个人的登录态。
  static Future<void> clear() async {
    if (!await AppWebViewEnv.ensureInitialized()) return;
    try {
      await AppWebViewEnv.cookieManager().deleteAllCookies();
    } catch (e) {
      debugPrint('[web_cookies] 清理 cookie 失败: $e');
    }
    try {
      if (!AppWebViewEnv.isWindows) {
        await WebStorageManager.instance().deleteAllData();
      } else {
        await AppWebViewEnv.clearWindowsBrowsingData();
      }
    } catch (e) {
      debugPrint('[web_cookies] 清理网页存储/缓存失败: $e');
    }
  }

  /// 把 [cookies] 中与 [targetUrl] 同站的 cookie 注入 WebView（支持父域 `Domain` 与 `httpOnly`）。
  static Future<int> writeCasCookies(
    List<CasCookie> cookies,
    String targetUrl,
  ) async {
    if (cookies.isEmpty) return 0;
    if (!await AppWebViewEnv.ensureInitialized()) return 0;
    final targetUri = Uri.tryParse(targetUrl);
    if (targetUri == null ||
        (targetUri.scheme != 'http' && targetUri.scheme != 'https')) {
      return 0;
    }
    final targetHost = targetUri.host.toLowerCase();
    if (targetHost.isEmpty) return 0;
    final site = siteOf(targetHost);
    if (site.isEmpty) return 0;

    final manager = AppWebViewEnv.cookieManager();
    final seen = <String>{};
    var count = 0;
    for (final c in cookies) {
      if (c.expiresAt != null && !c.expiresAt!.isAfter(DateTime.now())) {
        continue;
      }
      final bare = c.domain.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
      if (bare.isEmpty) continue;
      if (bare != site && !bare.endsWith('.$site')) continue;
      if (!seen.add('$bare|${c.path}|${c.name}')) continue;

      final path = c.path.isEmpty ? '/' : c.path;
      try {
        await manager.setCookie(
          url: WebUri('https://$bare/'),
          name: c.name,
          value: c.value,
          path: path,
          domain: c.domain.startsWith('.') ? c.domain : null,
          isSecure: c.secure,
          expiresDate: c.expiresAt?.millisecondsSinceEpoch,
        );
        count++;
      } catch (e) {
        debugPrint('[web_cookies] 写入 cookie 失败 (${c.name}): $e');
      }
    }
    return count;
  }

  /// 生成注入计划：把 [cookies] 里**与目标同站**的 cookie 转成
  /// `(url, Set-Cookie 串, expiresDate)`，供单测验证同站隔离与父域规则。
  static List<({String url, String cookie, int? expiresDate})> buildInjection(
    List<CasCookie> cookies,
    String targetUrl,
  ) {
    final targetUri = Uri.tryParse(targetUrl);
    if (targetUri == null ||
        (targetUri.scheme != 'http' && targetUri.scheme != 'https')) {
      return const <({String url, String cookie, int? expiresDate})>[];
    }
    final targetHost = targetUri.host.toLowerCase();
    if (targetHost.isEmpty) {
      return const <({String url, String cookie, int? expiresDate})>[];
    }
    final site = siteOf(targetHost);
    if (site.isEmpty) {
      return const <({String url, String cookie, int? expiresDate})>[];
    }

    final out = <({String url, String cookie, int? expiresDate})>[];
    final seen = <String>{};
    final now = DateTime.now();
    for (final c in cookies) {
      if (c.expiresAt != null && !c.expiresAt!.isAfter(now)) continue;
      final bare = c.domain.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
      if (bare.isEmpty) continue;
      if (bare != site && !bare.endsWith('.$site')) continue;
      if (!seen.add('$bare|${c.path}|${c.name}')) continue;

      final path = c.path.isEmpty ? '/' : c.path;
      final buffer = StringBuffer('${c.name}=${c.value}; Path=$path');
      // 只有原本就是父域 cookie（以 . 开头）才写 Domain；host-only 的
      // 写到它自己的主机上即可，写 Domain 反而会扩大作用域。
      if (c.domain.startsWith('.')) {
        buffer.write('; Domain=${c.domain}');
      }
      if (c.secure) buffer.write('; Secure');
      out.add((
        url: 'https://$bare/',
        cookie: buffer.toString(),
        expiresDate: c.expiresAt?.millisecondsSinceEpoch,
      ));
    }
    return out;
  }

  /// 粗略的「站点」判定：`libspace.usst.edu.cn` → `usst.edu.cn`，
  /// `i.chaoxing.com` → `chaoxing.com`。
  @visibleForTesting
  static String siteOf(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return '';
    if (RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(normalized)) {
      return normalized;
    }
    const twoLevel = <String>{
      'edu.cn',
      'com.cn',
      'net.cn',
      'org.cn',
      'gov.cn',
      'ac.cn',
      'edu.hk',
    };
    if (twoLevel.contains(normalized)) return '';
    final parts = normalized.split('.').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    if (parts.length <= 2) return parts.join('.');
    final lastTwo = parts.sublist(parts.length - 2).join('.');
    if (twoLevel.contains(lastTwo)) {
      return parts.sublist(parts.length - 3).join('.');
    }
    return lastTwo;
  }

  /// `Cookie` 头 → cookie 列表，例如 `_uid=123; _d=abc; fid=42`。
  @visibleForTesting
  static List<CasCookie> parseCookieHeader(
    String raw, {
    required String domain,
  }) {
    final out = <CasCookie>[];
    for (final piece in raw.split(';')) {
      final text = piece.trim();
      if (text.isEmpty) continue;
      final eq = text.indexOf('=');
      if (eq <= 0) continue;
      final name = text.substring(0, eq).trim();
      final value = text.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      out.add(CasCookie(name: name, value: value, domain: domain, path: '/'));
    }
    return out;
  }

  /// cookie 的归属域：chaoxing 的子域统一记到 `.chaoxing.com`，
  /// 这样 `i.chaoxing.com` / `mooc1.chaoxing.com` 都能带上；
  /// 其它域名按 host-only 处理（别把 `edu.cn` 当成可共享的域）。
  @visibleForTesting
  static String cookieDomain(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    if (host.isEmpty) return '';
    if (host == 'chaoxing.com' || host.endsWith('.chaoxing.com')) {
      return '.chaoxing.com';
    }
    return host;
  }
}
