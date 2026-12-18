import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/chaoxing/web_cookie_bridge.dart';

void main() {
  group('WebView cookie 归一化与去重', () {
    test('保留 secure 与毫秒级 UTC expiresAt，过滤过期 Cookie', () {
      final future = DateTime.now().toUtc().add(const Duration(days: 1));
      final expiresDate = future.millisecondsSinceEpoch;
      final cookies = WebCookieBridge.normalizeAndDedupe([
        (
          url: 'https://i.chaoxing.com/',
          cookies: [
            Cookie(
              name: 'secure',
              value: 'valid',
              isSecure: true,
              expiresDate: expiresDate,
            ),
            Cookie(name: 'session', value: 'valid', isSecure: false),
            Cookie(name: 'zero', value: 'valid', expiresDate: 0),
            Cookie(name: 'negative', value: 'valid', expiresDate: -1),
            Cookie(name: 'expired', value: 'old', expiresDate: 1),
          ],
        ),
      ]);
      expect(cookies.map((c) => c.name), [
        'secure',
        'session',
        'zero',
        'negative',
      ]);
      expect(cookies.first.secure, isTrue);
      expect(cookies.first.expiresAt?.millisecondsSinceEpoch, expiresDate);
      expect(cookies.first.expiresAt?.isUtc, isTrue);
      expect(cookies.skip(1).map((c) => c.secure), everyElement(isFalse));
      expect(cookies.skip(1).map((c) => c.expiresAt), everyElement(isNull));
    });

    test('同名不同域或路径不覆盖，保留真实作用域', () {
      final cookies = WebCookieBridge.normalizeAndDedupe([
        (
          url: 'https://i.chaoxing.com/',
          cookies: [
            Cookie(
              name: 'sid',
              value: 'root',
              domain: '.chaoxing.com',
              path: '/',
            ),
            Cookie(
              name: 'sid',
              value: 'course',
              domain: '.chaoxing.com',
              path: '/course',
            ),
            Cookie(
              name: 'sid',
              value: 'host',
              domain: 'i.chaoxing.com',
              path: '/',
            ),
          ],
        ),
        (
          url: 'https://passport2.chaoxing.com/',
          cookies: [
            Cookie(
              name: 'sid',
              value: 'passport',
              domain: 'passport2.chaoxing.com',
              path: '/',
            ),
            Cookie(
              name: 'sid',
              value: 'duplicate',
              domain: '.CHAOXING.COM',
              path: '/course',
            ),
          ],
        ),
      ]);
      expect(cookies.map((c) => (c.value, c.domain, c.path)), [
        ('root', '.chaoxing.com', '/'),
        ('course', '.chaoxing.com', '/course'),
        ('host', 'i.chaoxing.com', '/'),
        ('passport', 'passport2.chaoxing.com', '/'),
      ]);
      final plan = WebCookieBridge.buildInjection(
        cookies,
        'https://i.chaoxing.com/',
      );
      expect(plan, hasLength(4));
      expect(plan[1].cookie, contains('Path=/course; Domain=.chaoxing.com'));
      expect(plan[2].cookie, isNot(contains('Domain=')));
    });

    test('仅缺失域时回退，真实元数据优先于回退值', () {
      final cookies = WebCookieBridge.normalizeAndDedupe([
        (
          url: 'https://i.chaoxing.com/',
          cookies: [
            Cookie(name: 'sid', value: 'fallback'),
            Cookie(name: 'missing', value: 'value', domain: '  ', path: ''),
            Cookie(
              name: 'sid',
              value: 'real',
              domain: ' CHAOXING.COM ',
              path: '/',
            ),
            Cookie(name: 'sid', value: 'later-fallback'),
            Cookie(
              name: 'path',
              value: 'value',
              domain: 'i.chaoxing.com',
              path: 'invalid',
            ),
            Cookie(name: ' ', value: 'ignored', domain: '.chaoxing.com'),
          ],
        ),
      ]);
      expect(cookies, hasLength(3));
      expect(cookies.first.value, 'real');
      expect(cookies.first.domain, 'chaoxing.com');
      expect(cookies[1].domain, '.chaoxing.com');
      expect(cookies.map((c) => c.path), everyElement('/'));
    });

    test('非法非空域不扩大为回退域，缺失且无回退域的 cookie 丢弃', () {
      final cookies = WebCookieBridge.normalizeAndDedupe([
        (
          url: 'https://i.chaoxing.com/',
          cookies: [
            for (final domain in [
              '.',
              '..chaoxing.com',
              'https://i.chaoxing.com',
              '-i.chaoxing.com',
              'i..chaoxing.com',
              '. chaoxing.com',
            ])
              Cookie(name: 'sid', value: 'ignored', domain: domain),
          ],
        ),
        (url: 'not a url', cookies: [Cookie(name: 'sid', value: 'ignored')]),
      ]);
      expect(cookies, isEmpty);
    });
  });

  group('解析 Cookie 头', () {
    test('普通的 name=value 列表', () {
      final cookies = WebCookieBridge.parseCookieHeader(
        '_uid=123456; _d=abcdef; fid=207; uf=abc%2Bdef',
        domain: '.chaoxing.com',
      );
      expect(cookies.length, 4);
      expect(cookies.first.name, '_uid');
      expect(cookies.first.value, '123456');
      expect(cookies.first.domain, '.chaoxing.com');
      expect(cookies.first.path, '/');
      // 值里的 = 和 % 要原样保留
      expect(cookies.last.value, 'abc%2Bdef');
    });

    test('多余空格 / 空段 / 残缺项都跳过', () {
      final cookies = WebCookieBridge.parseCookieHeader(
        '  a=1 ;; b = 2 ; =oops; noequals ',
        domain: 'i.chaoxing.com',
      );
      expect(cookies.map((c) => c.name).toList(), ['a', 'b']);
      expect(cookies.last.value, '2');
    });

    test('空串返回空列表', () {
      expect(
        WebCookieBridge.parseCookieHeader('', domain: '.chaoxing.com'),
        isEmpty,
      );
    });
  });

  group('cookie 归属域', () {
    test('chaoxing 的子域统一记到 .chaoxing.com', () {
      expect(
        WebCookieBridge.cookieDomain('https://i.chaoxing.com/'),
        '.chaoxing.com',
      );
      expect(
        WebCookieBridge.cookieDomain('https://passport2.chaoxing.com/'),
        '.chaoxing.com',
      );
      expect(
        WebCookieBridge.cookieDomain('https://chaoxing.com/'),
        '.chaoxing.com',
      );
    });

    test('别的域名按 host-only，不能把 edu.cn 当成可共享域', () {
      expect(
        WebCookieBridge.cookieDomain('https://www.sbc.usst.edu.cn/'),
        'www.sbc.usst.edu.cn',
      );
      expect(
        WebCookieBridge.cookieDomain('https://jwgl.usst.edu.cn/'),
        'jwgl.usst.edu.cn',
      );
    });

    test('非法 URL 返回空串', () {
      expect(WebCookieBridge.cookieDomain('not a url'), '');
    });
  });

  group('匹配', () {
    test('解析出来的 cookie 能匹配 chaoxing 各子域', () {
      final cookie = WebCookieBridge.parseCookieHeader(
        '_uid=1',
        domain: '.chaoxing.com',
      ).single;
      expect(cookie.matchesHost('i.chaoxing.com'), isTrue);
      expect(cookie.matchesHost('mooc1.chaoxing.com'), isTrue);
      expect(cookie.matchesHost('example.com'), isFalse);
    });
  });

  group('WebView cookie 注入计划', () {
    test('buildInjection 过滤过期项并透传 expiresDate 与 secure', () {
      final now = DateTime.now().toUtc();
      final expiresAt = now.add(const Duration(days: 1));
      final plan = WebCookieBridge.buildInjection([
        CasCookie(
          name: 'sid',
          value: 'expired',
          domain: '.chaoxing.com',
          path: '/',
          expiresAt: now,
        ),
        CasCookie(
          name: 'sid',
          value: 'valid',
          domain: '.chaoxing.com',
          path: '/',
          secure: true,
          expiresAt: expiresAt,
        ),
        const CasCookie(
          name: 'session',
          value: 'valid',
          domain: 'i.chaoxing.com',
          path: '/',
          secure: false,
        ),
      ], 'https://i.chaoxing.com/');
      expect(plan, hasLength(2));
      expect(plan.first.cookie, startsWith('sid=valid;'));
      expect(plan.first.cookie, contains('; Secure'));
      expect(plan.first.expiresDate, expiresAt.millisecondsSinceEpoch);
      expect(plan.last.cookie, isNot(contains('; Secure')));
      expect(plan.last.expiresDate, isNull);
    });

    test('同站的兄弟域也要注入（CAS 的 ids6 一跳靠它）', () {
      final cookies = <CasCookie>[
        // CAS 会话：host-only 落在 ids6 上
        const CasCookie(
          name: 'CASTGC',
          value: 'tgt-1',
          path: '/',
          domain: 'ids6.usst.edu.cn',
        ),
        // 父域 cookie
        const CasCookie(
          name: 'JSESSIONID',
          value: 'sess-1',
          path: '/',
          domain: '.usst.edu.cn',
        ),
      ];

      // 目标是 libspace —— 和 ids6 是兄弟域，旧逻辑会把 CASTGC 整条丢掉
      final plan = WebCookieBridge.buildInjection(
        cookies,
        'https://libspace.usst.edu.cn/student/studentIndex',
      );

      expect(plan.length, 2);
      expect(
        plan.map((e) => e.url),
        containsAll(<String>[
          'https://ids6.usst.edu.cn/',
          'https://usst.edu.cn/',
        ]),
      );

      final castgc = plan.firstWhere((e) => e.cookie.contains('CASTGC'));
      expect(castgc.cookie, contains('Path=/'));
      // host-only cookie 不该写 Domain（写了会扩大作用域）
      expect(castgc.cookie, isNot(contains('Domain=')));

      final parent = plan.firstWhere((e) => e.cookie.contains('JSESSIONID'));
      // 父域 cookie 必须带 Domain，才能被兄弟域命中
      expect(parent.cookie, contains('Domain=.usst.edu.cn'));
    });

    test('绝不把 usst 的会话注入到 chaoxing', () {
      final plan = WebCookieBridge.buildInjection(<CasCookie>[
        const CasCookie(
          name: 'CASTGC',
          value: 'tgt-1',
          path: '/',
          domain: 'ids6.usst.edu.cn',
        ),
      ], 'https://i.chaoxing.com/');
      expect(plan, isEmpty);
    });

    test('chaoxing 站内各子域互相注入', () {
      final plan = WebCookieBridge.buildInjection(<CasCookie>[
        const CasCookie(
          name: '_uid',
          value: '1',
          path: '/',
          domain: '.chaoxing.com',
        ),
        const CasCookie(
          name: 'fid',
          value: '42',
          path: '/',
          domain: 'passport2.chaoxing.com',
        ),
      ], 'https://i.chaoxing.com/');
      expect(plan.length, 2);
      expect(
        plan.map((e) => e.url),
        contains('https://passport2.chaoxing.com/'),
      );
    });

    test('站点判定：edu.cn 是二级后缀', () {
      expect(WebCookieBridge.siteOf('libspace.usst.edu.cn'), 'usst.edu.cn');
      expect(WebCookieBridge.siteOf('ids6.usst.edu.cn'), 'usst.edu.cn');
      expect(WebCookieBridge.siteOf('i.chaoxing.com'), 'chaoxing.com');
      expect(WebCookieBridge.siteOf('chaoxing.com'), 'chaoxing.com');
      expect(WebCookieBridge.siteOf('localhost'), 'localhost');
    });

    test('非法目标地址返回空计划', () {
      expect(
        WebCookieBridge.buildInjection(<CasCookie>[
          const CasCookie(
            name: 'a',
            value: '1',
            path: '/',
            domain: '.usst.edu.cn',
          ),
        ], 'not a url'),
        isEmpty,
      );
    });

    test('IPv4 不做后缀截断、公共后缀与非 HTTP 协议返回空计划', () {
      expect(WebCookieBridge.siteOf('10.1.2.3'), '10.1.2.3');
      expect(WebCookieBridge.siteOf('edu.cn'), '');

      const ipCookie = CasCookie(
        name: 'sid',
        value: 'v1',
        path: '/',
        domain: '10.1.2.3',
      );
      expect(
        WebCookieBridge.buildInjection(const <CasCookie>[
          ipCookie,
        ], 'https://192.1.2.3/'),
        isEmpty,
      );

      const usstCookie = CasCookie(
        name: 'CASTGC',
        value: 'tgt-1',
        path: '/',
        domain: 'ids6.usst.edu.cn',
      );
      expect(
        WebCookieBridge.buildInjection(const <CasCookie>[
          usstCookie,
        ], 'https://edu.cn/'),
        isEmpty,
      );
      expect(
        WebCookieBridge.buildInjection(const <CasCookie>[
          usstCookie,
        ], 'javascript://ids6.usst.edu.cn/'),
        isEmpty,
      );
    });
  });
}
