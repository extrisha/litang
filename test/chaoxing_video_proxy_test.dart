import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/pages/chaoxing_video_page.dart';

void main() {
  test(
    'ChaoxingLocalVideoProxy 注入 Referer/UA、透传 Range 且拒绝无 token 请求',
    () async {
      String? seenReferer;
      String? seenUa;
      String? seenRange;

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((req) async {
        seenReferer = req.headers.value(HttpHeaders.refererHeader);
        seenUa = req.headers.value(HttpHeaders.userAgentHeader);
        seenRange = req.headers.value(HttpHeaders.rangeHeader);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp4');
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes 0-4/10',
        );
        req.response.add(utf8.encode('hello'));
        await req.response.close();
      });

      final proxy = await ChaoxingLocalVideoProxy.start(
        targetUrl: 'http://127.0.0.1:${upstream.port}/video.mp4',
        referer: 'https://mooc1.chaoxing.com/',
        userAgent: 'TestUA/1.0',
      );
      addTearDown(proxy.close);

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      // 无效路径返回 403
      final badUri = Uri.parse(proxy.url).replace(path: '/v/wrong');
      final badReq = await client.getUrl(badUri);
      final badRes = await badReq.close();
      expect(badRes.statusCode, HttpStatus.forbidden);

      // 合法请求透传 Range 并注入 Referer / UA
      final okReq = await client.getUrl(Uri.parse(proxy.url));
      okReq.headers.set(HttpHeaders.rangeHeader, 'bytes=0-4');
      final okRes = await okReq.close();
      final body = await utf8.decodeStream(okRes);

      expect(okRes.statusCode, HttpStatus.partialContent);
      expect(
        okRes.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 0-4/10',
      );
      expect(body, 'hello');
      expect(seenReferer, 'https://mooc1.chaoxing.com/');
      expect(seenUa, 'TestUA/1.0');
      expect(seenRange, 'bytes=0-4');
    },
  );
}
