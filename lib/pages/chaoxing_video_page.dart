import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/attachment_cache.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/http/api_client.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_toast.dart';
import '../widgets/attachment_opener.dart';
import '../widgets/cookie_web_view.dart';

/// 学习通视频内置播放页。
class ChaoxingVideoPage extends StatefulWidget {
  const ChaoxingVideoPage({super.key, required this.title, required this.url});

  final String title;
  final String url;

  @override
  State<ChaoxingVideoPage> createState() => _ChaoxingVideoPageState();
}

class _ChaoxingVideoPageState extends State<ChaoxingVideoPage> {
  static const String _chaoxingReferer = 'https://mooc1.chaoxing.com/';
  static const String _chaoxingUa =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  VideoPlayerController? _controller;
  String? _error;
  bool _downloading = false;
  bool _downloadCancelled = false;
  String? _downloadKey;
  ChaoxingLocalVideoProxy? _proxy;
  String? _proxyUrl;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    if (_isWindows) {
      unawaited(_initWindowsProxy());
    } else {
      _init();
    }
  }

  Future<void> _initWindowsProxy() async {
    try {
      final proxy = await ChaoxingLocalVideoProxy.start(
        targetUrl: widget.url,
        referer: _chaoxingReferer,
        userAgent: _chaoxingUa,
      );
      if (!mounted) {
        await proxy.close();
        return;
      }
      setState(() {
        _proxy = proxy;
        _proxyUrl = proxy.url;
      });
    } catch (e) {
      debugPrint('[video] 启动本地视频代理失败: $e');
      if (mounted) setState(() => _error = '视频加载失败，请检查网络或用其他应用打开');
    }
  }

  Future<void> _init() async {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      // 学习通 CDN（*.cldisk.com）会校验请求头：裸请求返回 403，
      // 带上 Referer/UA 才返回 206 video/mp4。video_player 默认什么都不带。
      httpHeaders: const <String, String>{
        'User-Agent': _chaoxingUa,
        'Referer': _chaoxingReferer,
      },
    );
    try {
      await controller.initialize();
      if (!mounted) {
        // 初始化期间页面已经关了：dispose() 拿到的是 null，这里必须自己释放，
        // 否则视频解码器会一直挂着。
        await controller.dispose();
        return;
      }
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (e) {
      // 403 / 编码不支持都会走到这里，打出原因才好排查
      debugPrint('[video] 初始化失败: $e');
      await controller.dispose();
      if (mounted) setState(() => _error = '视频加载失败，请检查网络或用其他应用打开');
    }
  }

  @override
  void dispose() {
    final key = _downloadKey;
    if (key != null) {
      _downloadCancelled = true;
      AttachmentCache.cancel(key);
    }
    unawaited(_proxy?.close());
    _controller?.dispose();
    super.dispose();
  }

  String _buildVideoHtml(String url) {
    final escapedUrl = const HtmlEscape(HtmlEscapeMode.attribute).convert(url);
    final escapedTitle = const HtmlEscape(HtmlEscapeMode.element)
        .convert(widget.title);
    return '''
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>$escapedTitle</title>
<style>
  html, body {
    margin: 0;
    padding: 0;
    width: 100%;
    height: 100%;
    background: #000;
    overflow: hidden;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  video {
    width: 100%;
    height: 100%;
    max-width: 100%;
    max-height: 100%;
    object-fit: contain;
    outline: none;
  }
</style>
</head>
<body>
  <video controls autoplay playsinline src="$escapedUrl"></video>
</body>
</html>
''';
  }

  String _videoCacheFileName() {
    final trimmed = widget.title.trim();
    final base = trimmed.isEmpty ? 'chaoxing_video' : trimmed;
    final lower = base.toLowerCase();
    for (final ext in const <String>[
      '.mp4',
      '.flv',
      '.wmv',
      '.avi',
      '.rmvb',
      '.mpg',
      '.mpeg',
      '.mov',
      '.m4v',
      '.mkv',
      '.webm',
    ]) {
      if (lower.endsWith(ext)) return base;
    }
    final uriExt = Uri.tryParse(widget.url)?.path.toLowerCase() ?? '';
    for (final ext in const <String>['.mp4', '.mov', '.m4v', '.webm', '.mkv']) {
      if (uriExt.endsWith(ext)) return '$base$ext';
    }
    return '$base.mp4';
  }

  Future<void> _downloadAndOpenExternal() async {
    if (_downloading) {
      final key = _downloadKey;
      if (key != null) {
        _downloadCancelled = true;
        AttachmentCache.cancel(key);
      }
      return;
    }
    final urlHash = sha256.convert(utf8.encode(widget.url)).toString();
    final key = AttachmentCache.key(
      source: 'chaoxing_video',
      account: JwglAuth.instance.savedUsername,
      attachmentId: urlHash.substring(0, 24),
      version: 'v1',
    );
    final fileName = _videoCacheFileName();
    setState(() {
      _downloading = true;
      _downloadCancelled = false;
      _downloadKey = key;
    });
    final dio = ApiClient.scoped(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 10),
    );
    try {
      final path = await AttachmentCache.download(
        key: key,
        name: fileName,
        receive: (savePath, cancelToken) => dio.download(
          widget.url,
          savePath,
          cancelToken: cancelToken,
          options: Options(
            headers: const <String, String>{
              'User-Agent': _chaoxingUa,
              'Referer': _chaoxingReferer,
            },
            extra: const <String, dynamic>{'skipRetry': true},
          ),
        ),
      );
      if (!mounted) return;
      await AttachmentPreview.openWithSystem(
        context,
        path: path,
        name: fileName,
      );
    } catch (e) {
      final isCancelled =
          _downloadCancelled ||
          (e is DioException && e.type == DioExceptionType.cancel);
      if (!isCancelled && mounted) {
        AppToast.show(context, '视频下载失败，请稍后重试');
      }
      debugPrint('[video] 下载外部打开失败: $e');
    } finally {
      dio.close();
      if (mounted) {
        setState(() {
          _downloading = false;
          _downloadCancelled = false;
          _downloadKey = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          if (_isWindows)
            IconButton(
              tooltip: _downloading ? '取消下载' : '下载并用系统播放器打开',
              onPressed: _downloadAndOpenExternal,
              icon: _downloading
                  ? const AppSpinner.inline()
                  : const Icon(PhosphorIconsRegular.arrowSquareOut, size: 20),
            ),
        ],
      ),
      body: _isWindows
          ? (_error != null
                ? Center(
                    child: Text(
                      _error!,
                      style: TextStyle(color: p.textSecondary),
                    ),
                  )
                : _proxyUrl == null
                ? const Center(child: AppSpinner())
                : CookieWebView(
                    url: _proxyUrl!,
                    html: _buildVideoHtml(_proxyUrl!),
                  ))
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(_error!, style: TextStyle(color: p.textSecondary)),
                  const SizedBox(height: AppSpace.sm),
                  TextButton(
                    onPressed: () async {
                      try {
                        await launchUrl(
                          Uri.parse(widget.url),
                          mode: LaunchMode.externalApplication,
                        );
                      } catch (_) {
                        // 忽略
                      }
                    },
                    child: const Text('用其他应用打开'),
                  ),
                ],
              ),
            )
          : controller == null
          ? const Center(child: AppSpinner())
          : Column(
              children: <Widget>[
                AspectRatio(
                  aspectRatio: controller.value.aspectRatio == 0
                      ? 16 / 9
                      : controller.value.aspectRatio,
                  child: VideoPlayer(controller),
                ),
                VideoProgressIndicator(
                  controller,
                  allowScrubbing: true,
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    IconButton(
                      iconSize: 34,
                      // 读屏要能听出这是播放还是暂停，不能只念「按钮」
                      tooltip: controller.value.isPlaying ? '暂停' : '播放',
                      onPressed: () {
                        if (controller.value.isPlaying) {
                          controller.pause();
                        } else {
                          controller.play();
                        }
                        setState(() {});
                      },
                      icon: Icon(
                        controller.value.isPlaying
                            ? PhosphorIconsFill.pauseCircle
                            : PhosphorIconsFill.playCircle,
                        color: p.usstRedText,
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// 仅监听本机回环地址的视频转发代理，为 WebView2 `<video>` 补充 `Referer` / `User-Agent` 并透传 `Range`。
class ChaoxingLocalVideoProxy {
  ChaoxingLocalVideoProxy._(
    this._server,
    this._client,
    this._token,
    this._targetUrl,
    this._referer,
    this._userAgent,
  );

  final HttpServer _server;
  final HttpClient _client;
  final String _token;
  final String _targetUrl;
  final String _referer;
  final String _userAgent;

  String get url => Uri(
    scheme: 'http',
    host: InternetAddress.loopbackIPv4.address,
    port: _server.port,
    path: '/v/$_token',
  ).toString();

  static Future<ChaoxingLocalVideoProxy> start({
    required String targetUrl,
    required String referer,
    required String userAgent,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = HttpClient();
    final rng = math.Random.secure();
    final token = List<String>.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final proxy = ChaoxingLocalVideoProxy._(
      server,
      client,
      token,
      targetUrl,
      referer,
      userAgent,
    );
    unawaited(proxy._serve());
    return proxy;
  }

  Future<void> _serve() async {
    await for (final request in _server) {
      unawaited(_handleRequest(request));
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final expectedPath = '/v/$_token';
    if (request.uri.path != expectedPath ||
        (request.method != 'GET' && request.method != 'HEAD')) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }

    try {
      final upstreamReq = await _client.openUrl(
        request.method,
        Uri.parse(_targetUrl),
      );
      upstreamReq.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      upstreamReq.headers.set(HttpHeaders.refererHeader, _referer);
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null && range.isNotEmpty) {
        upstreamReq.headers.set(HttpHeaders.rangeHeader, range);
      }
      final ifRange = request.headers.value(HttpHeaders.ifRangeHeader);
      if (ifRange != null && ifRange.isNotEmpty) {
        upstreamReq.headers.set(HttpHeaders.ifRangeHeader, ifRange);
      }

      final upstreamRes = await upstreamReq.close();
      final out = request.response;
      out.statusCode = upstreamRes.statusCode;
      out.bufferOutput = false;
      for (final header in const <String>[
        HttpHeaders.contentTypeHeader,
        HttpHeaders.contentLengthHeader,
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
      ]) {
        final value = upstreamRes.headers.value(header);
        if (value != null && value.isNotEmpty) {
          out.headers.set(header, value);
        }
      }
      if (request.method == 'HEAD') {
        await upstreamRes.drain<void>();
      } else {
        await out.addStream(upstreamRes);
      }
      await out.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    try {
      await _server.close(force: true);
    } catch (_) {}
    try {
      _client.close(force: true);
    } catch (_) {}
  }
}
