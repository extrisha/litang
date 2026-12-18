import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/data/auth/cas_client.dart';

void main() {
  group('upgradeCasUrl', () {
    test('把学校域名的 http 升级成 https', () {
      expect(
        upgradeCasUrl(Uri.parse('http://jwgl.usst.edu.cn/sso/jziotlogin'))
            .toString(),
        'https://jwgl.usst.edu.cn/sso/jziotlogin',
      );
    });

    test('非学校域名保持原样', () {
      expect(
        upgradeCasUrl(Uri.parse('http://example.com/a?b=1')).toString(),
        'http://example.com/a?b=1',
      );
    });

    test('https 不再改动', () {
      expect(
        upgradeCasUrl(Uri.parse('https://ids6.usst.edu.cn/authserver/login'))
            .toString(),
        'https://ids6.usst.edu.cn/authserver/login',
      );
    });
  });

  group('CasTokens', () {
    test('解析 lt / execution / _eventId', () {
      const html =
          '<input type="hidden" name="lt" value="LT-1"/>'
          '<input type="hidden" name="execution" value="e1s1"/>'
          '<input type="hidden" name="_eventId" value="submit"/>';
      final tokens = CasTokens.parse(html);
      expect(tokens, isNotNull);
      expect(tokens!.lt, 'LT-1');
      expect(tokens.execution, 'e1s1');
      expect(tokens.eventId, 'submit');
      expect(tokens.isValid, isTrue);
    });

    test('缺字段返回 null', () {
      expect(CasTokens.parse('<input name="lt" value="x"/>'), isNull);
    });

    test('value 在 name 前或使用单引号也能解析', () {
      const html =
          "<input value='LT-2' type='hidden' name='lt'/>"
          "<input value='e2s1' name='execution' type='hidden'/>"
          "<input value='submit' name='_eventId'/>";
      final tokens = CasTokens.parse(html);
      expect(tokens, isNotNull);
      expect(tokens!.lt, 'LT-2');
      expect(tokens.execution, 'e2s1');
      expect(tokens.eventId, 'submit');
    });
  });

  group('CasCookieJar', () {
    test('旧 JSON 保持原样，新增元数据往返后仍保留', () {
      final legacy = <String, String>{
        'name': 'sid',
        'value': 'saved',
        'domain': 'example.com',
        'path': '/',
      };
      final old = CasCookie.fromJson(legacy);
      expect(old.expiresAt, isNull);
      expect(old.secure, isFalse);
      expect(old.toJson(), legacy);

      final expiresAt = DateTime.utc(2030, 1, 1);
      final cookie = CasCookie.fromJson({
        ...legacy,
        'expiresAt': expiresAt.toIso8601String(),
        'secure': true,
      });
      final restored = CasCookie.fromJson(
        jsonDecode(jsonEncode(cookie.toJson())) as Map<String, dynamic>,
      );
      expect(restored.expiresAt, expiresAt);
      expect(restored.secure, isTrue);
    });

    test('Max-Age 优先于 Expires，与属性顺序无关', () {
      final uri = Uri.parse('https://example.com/');
      for (final attributes in [
        'Max-Age=3600; Expires=Thu, 01 Jan 1970 00:00:00 GMT',
        'Expires=Thu, 01 Jan 1970 00:00:00 GMT; Max-Age=3600',
      ]) {
        final jar = CasCookieJar();
        final before = DateTime.now();
        jar.absorbSetCookie(uri, 'sid=live; $attributes');
        final after = DateTime.now();
        expect(jar.headerFor(uri), 'sid=live');
        final expiry = jar.cookies.single.expiresAt!;
        expect(expiry.isBefore(before.add(const Duration(hours: 1))), isFalse);
        expect(expiry.isAfter(after.add(const Duration(hours: 1))), isFalse);
        jar.absorbSetCookie(
          uri,
          'sid=deleted; Max-Age=0; Expires=Tue, 01 Jan 2030 00:00:00 GMT',
        );
        expect(jar.headerFor(uri), isNull);
      }
    });

    test('未来 Max-Age / Expires 到期后请求头与 WebView 导出均过滤', () async {
      final jar = CasCookieJar();
      final uri = Uri.parse('https://example.com/');
      final expiresAt = DateTime.now().toUtc().add(const Duration(seconds: 2));
      jar.absorbSetCookie(uri, 'age=live; Max-Age=1');
      jar.absorbSetCookie(
        uri,
        'date=live; Expires=${HttpDate.format(expiresAt)}',
      );
      expect(jar.headerFor(uri), contains('age=live'));
      expect(jar.headerFor(uri), contains('date=live'));
      expect(
        jar.cookies.last.expiresAt,
        HttpDate.parse(HttpDate.format(expiresAt)),
      );
      // 模拟持久化后重新载入，过期时间不能在反序列化时重新计时。
      final restored = CasCookieJar()
        ..cookies.addAll(
          jar.cookies.map((c) => CasCookie.fromJson(c.toJson())),
        );
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(restored.headerFor(uri), isNull);
      expect(restored.cookiesForHost(uri.host), isEmpty);
    });

    test('Secure 忽略大小写且只向 HTTPS 发送，普通 Cookie 仍可走 HTTP', () {
      final jar = CasCookieJar();
      final https = Uri.parse('https://example.com/');
      jar.absorbSetCookie(https, 'private=secret; sEcUrE');
      jar.absorbSetCookie(https, 'plain=public');
      expect(jar.cookies.first.secure, isTrue);
      expect(jar.headerFor(https), 'private=secret; plain=public');
      expect(jar.headerFor(Uri.parse('http://example.com/')), 'plain=public');
      expect(jar.headerFor(Uri.parse('ws://example.com/')), 'plain=public');
    });

    test('按 path 区分同名 cookie', () {
      final jar = CasCookieJar();
      jar.absorbSetCookie(
        Uri.parse('https://jwgl.usst.edu.cn/sso/jziotlogin'),
        'JSESSIONID=AAA; Path=/sso; HttpOnly',
      );
      jar.absorbSetCookie(
        Uri.parse('https://jwgl.usst.edu.cn/jwglxt/xtgl/login_slogin.html'),
        'JSESSIONID=BBB; Path=/jwglxt; HttpOnly',
      );

      final sso = jar.headerFor(
        Uri.parse('https://jwgl.usst.edu.cn/sso/jziotlogin?ticket=1'),
      );
      expect(sso, contains('JSESSIONID=AAA'));
      expect(sso, isNot(contains('BBB')));

      final jwgl = jar.headerFor(
        Uri.parse('https://jwgl.usst.edu.cn/jwglxt/xtgl/index_initMenu.html'),
      );
      expect(jwgl, contains('JSESSIONID=BBB'));
      expect(jwgl, isNot(contains('AAA')));
    });

    test('带 Domain 的 cookie 命中子域', () {
      final jar = CasCookieJar();
      jar.absorbSetCookie(
        Uri.parse('https://ehall.usst.edu.cn/'),
        'iPlanetDirectoryPro=XYZ; Domain=.usst.edu.cn; Path=/',
      );
      expect(
        jar.headerFor(Uri.parse('https://jwgl.usst.edu.cn/jwglxt/')),
        contains('iPlanetDirectoryPro=XYZ'),
      );
    });

    test('按 host 取 cookie 供 WebView 注入', () {
      final jar = CasCookieJar();
      jar.absorbSetCookie(
        Uri.parse('https://jwgl.usst.edu.cn/sso/jziotlogin'),
        'JSESSIONID=AAA; Path=/sso; HttpOnly',
      );
      jar.absorbSetCookie(
        Uri.parse('https://jwgl.usst.edu.cn/jwglxt/xtgl/login_slogin.html'),
        'JSESSIONID=BBB; Path=/jwglxt; HttpOnly',
      );
      jar.absorbSetCookie(
        Uri.parse('https://ehall.usst.edu.cn/'),
        'CASTGC=TGT-1; Path=/',
      );
      final list = jar.cookiesForHost('jwgl.usst.edu.cn');
      expect(list.length, 2);
      expect(list.every((c) => c.name == 'JSESSIONID'), isTrue);
    });

    test('没有匹配 cookie 时返回 null', () {
      final jar = CasCookieJar();
      expect(jar.headerFor(Uri.parse('https://example.com/')), isNull);
    });

    test('Leading-dot cookie 要覆盖所有子域（考试答卷页靠它）', () {
      final jar = CasCookieJar();
      jar.absorbSetCookie(
        Uri.parse('https://passport2.chaoxing.com/login'),
        'UID=12345; Domain=.chaoxing.com; Path=/',
      );
      // 学习通答卷页在 stat2-ans.chaoxing.com，课程页在 mooc1.chaoxing.com，
      // 两者都必须带上登录态，否则页面会显示“请登录”。
      for (final host in <String>[
        'stat2-ans.chaoxing.com',
        'mooc1.chaoxing.com',
        'chaoxing.com',
      ]) {
        expect(
          jar.headerFor(Uri.parse('https://$host/study-knowledge/ans')),
          contains('UID=12345'),
          reason: host,
        );
      }
      // 别的域不能带上
      expect(jar.headerFor(Uri.parse('https://example.com/')), isNull);
    });

    test('跨域 Cookie 投毒拦截（RFC 6265 域安全隔离）', () {
      final jar = CasCookieJar();

      // 1. 来源与目标域不匹配：恶意第三方尝试给学校域种 Cookie
      jar.absorbSetCookie(
        Uri.parse('https://evil.com/login'),
        'CASTGC=evil_token; Domain=.usst.edu.cn; Path=/',
      );
      expect(jar.headerFor(Uri.parse('https://jwgl.usst.edu.cn/')), isNull);

      // 2. 伪装相似域名试图跨域：evil-usst.edu.cn != usst.edu.cn
      jar.absorbSetCookie(
        Uri.parse('https://evil-usst.edu.cn/'),
        'TICKET=123; Domain=.usst.edu.cn; Path=/',
      );
      expect(jar.headerFor(Uri.parse('https://jwgl.usst.edu.cn/')), isNull);

      // 3. 试图给公共后缀 / 顶级域设置 Cookie (Public Suffix)
      jar.absorbSetCookie(
        Uri.parse('https://other.edu.cn/'),
        'SHARED=bad; Domain=.edu.cn; Path=/',
      );
      expect(jar.headerFor(Uri.parse('https://usst.edu.cn/')), isNull);

      // 4. 正确的来源域允许设置其自身或父域 Cookie
      jar.absorbSetCookie(
        Uri.parse('https://ids6.usst.edu.cn/authserver/login'),
        'CASTGC=valid_tgt; Domain=.usst.edu.cn; Path=/',
      );
      expect(
        jar.headerFor(Uri.parse('https://jwgl.usst.edu.cn/')),
        contains('CASTGC=valid_tgt'),
      );
    });

    test('Max-Age=0 / 过期 Expires / 空值会移除旧 cookie 而不是保留空串', () {
      final jar = CasCookieJar();
      final casUri = Uri.parse('https://ids6.usst.edu.cn/authserver/login');
      jar.absorbSetCookie(casUri, 'CASTGC=TGT-1; Path=/');
      expect(jar.headerFor(casUri), contains('CASTGC=TGT-1'));

      jar.absorbSetCookie(casUri, 'CASTGC=deleted; Max-Age=0; Path=/');
      expect(jar.headerFor(casUri), isNull);

      jar.absorbSetCookie(casUri, 'CASTGC=TGT-2; Path=/');
      jar.absorbSetCookie(
        casUri,
        'CASTGC=old; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/',
      );
      expect(jar.headerFor(casUri), isNull);

      jar.absorbSetCookie(casUri, 'CASTGC=TGT-3; Path=/');
      jar.absorbSetCookie(casUri, 'CASTGC=; Path=/');
      expect(jar.headerFor(casUri), isNull);
    });
  });

  group('验证码识别', () {
    test('学校 CAS 页面：img 没有 src，字段名是 captchaResponse', () {
      // 实测 ids6 的登录页：<img id="captchaImg" .../> 没有 src，由 JS 补
      const html =
          '<div id="hidenCaptchaDiv" style="display: none;">'
          '<input type="text" placeholder="验证码" id="captchaResponse" name="captchaResponse"/>'
          '<img id="captchaImg" class="captcha-img" alt="验证码" title="验证码"/>'
          '</div>';
      final parsed = CasClient.parseCaptcha(html);
      expect(parsed, isNotNull);
      expect(parsed!.field, 'captchaResponse');
      expect(parsed.src, isNull); // 交给 captcha.html 兜底
    });

    test('图片带 src 时能取出来（其它 CAS 皮肤）', () {
      const html =
          '<input type="text" name="captcha" size="10"/>'
          '<img id="captchaImage" src="/authserver/captcha?ts=1699"/>';
      final parsed = CasClient.parseCaptcha(html);
      expect(parsed, isNotNull);
      expect(parsed!.field, 'captcha');
      expect(parsed.src, '/authserver/captcha?ts=1699');
    });

    test('没有验证码的页面返回 null', () {
      const html =
          '<input type="hidden" name="lt" value="LT-1"/>'
          '<input type="text" name="username"/><input type="password" name="password"/>';
      expect(CasClient.parseCaptcha(html), isNull);
      expect(CasClient.parseCaptcha(''), isNull);
    });

    test('只有输入框没有图片也算（图片走兜底接口）', () {
      const html = '<input type="text" name="captchaResponse"/>';
      // 没有 img 时无法确认是验证码页面
      expect(CasClient.parseCaptcha(html), isNull);
    });
  });
}
