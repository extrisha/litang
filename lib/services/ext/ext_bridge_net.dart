part of 'ext_bridge.dart';

const int _maxRedirects = 5;

const Set<String> _forbiddenFetchHeaders = <String>{
  'host',
  'content-length',
  'transfer-encoding',
  'connection',
};

const Set<String> _sensitiveRedirectHeaders = <String>{
  'authorization',
  'cookie',
  'proxy-authorization',
};

const Set<String> _allowedHttpMethods = <String>{
  'GET',
  'POST',
  'PUT',
  'DELETE',
};

/// 校验公网只读 GET 地址：仅允许 HTTPS 且域名在 `manifest.allowedHosts` 白名单内。
Uri _validatePublicGetUri(String rawUrl, Set<String> allowedHosts) {
  final uri = _validateHttpsUri(rawUrl);
  final host = uri.host.toLowerCase();
  if (!ExtPackage.isHostAllowed(host, allowedHosts)) {
    throw _BridgeDeniedException('host_denied', '域名未在允许列表中：$host');
  }
  return uri;
}

/// 校验外部打开的网页地址：仅允许合法 HTTPS 链接且禁止携带 userInfo。
Uri _validateHttpsUri(String rawUrl) {
  final trimmed = rawUrl.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.host.trim().isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const _BridgeDeniedException('invalid_url', '仅允许合法的 HTTPS 链接');
  }
  return uri;
}

extension _ExtBridgeNet on ExtBridge {
  Future<Map<String, dynamic>> _handlePublicGet(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final uri = _validatePublicGetUri(
      '${params['url'] ?? ''}',
      pkg.allowedHosts,
    );
    final override = publicGetOverride;
    if (override != null) {
      final res = await override(uri);
      return <String, dynamic>{'status': res.status, 'body': res.body};
    }
    final res = await _requestBinaryWithWhitelistedRedirects(
      pkg,
      method: 'GET',
      initialUri: uri,
      followRedirects: true,
      maxBytes: kExtMaxPackageBytes,
      timeoutMs: 15000,
      allowPartial: false,
    );
    return <String, dynamic>{
      'status': res.status,
      'body': utf8.decode(res.bytes, allowMalformed: true),
    };
  }

  Future<Map<String, dynamic>> _handleNetFetch(
    ExtPackage pkg,
    Map<String, dynamic> params,
  ) async {
    final uri = _validatePublicGetUri(
      '${params['url'] ?? ''}',
      pkg.allowedHosts,
    );
    final method = '${params['method'] ?? 'GET'}'.trim().toUpperCase();
    if (!_allowedHttpMethods.contains(method)) {
      throw _BridgeDeniedException('invalid_method', '不支持的请求方法：$method');
    }
    final headers = <String, String>{};
    final rawHeaders = params['headers'];
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        final key = entry.key.toString().trim();
        if (key.isEmpty || _forbiddenFetchHeaders.contains(key.toLowerCase())) {
          continue;
        }
        headers[key] = '${entry.value ?? ''}';
      }
    }
    final followRedirects = params['followRedirects'] != false;
    final body = params['body'];
    final rawResponseType = '${params['responseType'] ?? 'text'}'
        .trim()
        .toLowerCase();
    if (rawResponseType != 'text' && rawResponseType != 'base64') {
      throw _BridgeDeniedException(
        'invalid_args',
        '不支持的 responseType：$rawResponseType',
      );
    }

    final rawMaxBytes = (params['maxBytes'] as num?)?.toInt();
    final maxBytes = (rawMaxBytes ?? kExtMaxPackageBytes).clamp(
      1,
      kExtMaxFetchBinaryBytes,
    );
    final rawTimeout = (params['timeoutMs'] as num?)?.toInt();
    final timeoutMs = (rawTimeout ?? 10000).clamp(500, 15000);
    final allowPartial = params['allowPartial'] == true;

    if (rawResponseType == 'base64') {
      final binOverride = netFetchBinaryOverride;
      final res = binOverride != null
          ? await binOverride(
              method,
              uri,
              headers,
              body,
              followRedirects,
              maxBytes,
              timeoutMs,
              allowPartial,
            )
          : await _requestBinaryWithWhitelistedRedirects(
              pkg,
              method: method,
              initialUri: uri,
              headers: headers,
              body: body,
              followRedirects: followRedirects,
              maxBytes: maxBytes,
              timeoutMs: timeoutMs,
              allowPartial: allowPartial,
            );
      return <String, dynamic>{
        'status': res.status,
        'headers': res.headers,
        'body': '',
        'bodyBase64': base64Encode(res.bytes),
        'bytesRead': res.bytes.length,
        'truncated': res.truncated,
      };
    }

    final override = netFetchOverride;
    if (override != null) {
      final res = await override(method, uri, headers, body, followRedirects);
      return <String, dynamic>{
        'status': res.status,
        'headers': res.headers,
        'body': res.body,
      };
    }

    final res = await _requestBinaryWithWhitelistedRedirects(
      pkg,
      method: method,
      initialUri: uri,
      headers: headers,
      body: body,
      followRedirects: followRedirects,
      maxBytes: kExtMaxPackageBytes,
      timeoutMs: timeoutMs,
      allowPartial: false,
    );
    return <String, dynamic>{
      'status': res.status,
      'headers': res.headers,
      'body': utf8.decode(res.bytes, allowMalformed: true),
    };
  }

  Future<
    ({
      int status,
      Map<String, List<String>> headers,
      Uint8List bytes,
      bool truncated,
    })
  >
  _requestBinaryWithWhitelistedRedirects(
    ExtPackage pkg, {
    required String method,
    required Uri initialUri,
    Map<String, String> headers = const <String, String>{},
    Object? body,
    required bool followRedirects,
    required int maxBytes,
    required int timeoutMs,
    required bool allowPartial,
  }) async {
    var currentMethod = method;
    var currentUri = initialUri;
    var currentHeaders = Map<String, String>.from(headers);
    var currentBody = currentMethod == 'GET' ? null : body;
    final cancelToken = CancelToken();
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));

    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw const AppException(AppFailure.network, '请求超时，请检查网络后重试');
      }

      final Response<ResponseBody> resp;
      final headerTimer = Timer(remaining, () {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('header_timeout');
        }
      });
      try {
        resp = await _httpClient.requestUri<ResponseBody>(
          currentUri,
          data: currentMethod == 'GET' ? null : currentBody,
          cancelToken: cancelToken,
          options: Options(
            method: currentMethod,
            headers: currentHeaders.isEmpty ? null : currentHeaders,
            followRedirects: false,
            receiveTimeout: remaining,
            extra: (hop > 0 || currentMethod != 'GET')
                ? const <String, dynamic>{'skipRetry': true}
                : null,
            responseType: ResponseType.stream,
            validateStatus: (_) => true,
          ),
        );
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) {
          throw const AppException(AppFailure.network, '请求超时，请检查网络后重试');
        }
        rethrow;
      } finally {
        headerTimer.cancel();
      }

      final code = resp.statusCode ?? 0;
      final location = resp.headers.value('location')?.trim();
      final isRedirect =
          code == 301 ||
          code == 302 ||
          code == 303 ||
          code == 307 ||
          code == 308;
      if (followRedirects &&
          isRedirect &&
          location != null &&
          location.isNotEmpty) {
        final sub = resp.data?.stream.listen((_) {}, onError: (_) {});
        await sub?.cancel();
        if (hop == _maxRedirects) {
          throw const _BridgeDeniedException('too_many_redirects', '重定向次数过多');
        }
        final nextUri = currentUri.resolve(location);
        _validatePublicGetUri(nextUri.toString(), pkg.allowedHosts);
        if (nextUri.host.toLowerCase() != currentUri.host.toLowerCase() ||
            nextUri.port != currentUri.port) {
          currentHeaders.removeWhere(
            (k, _) => _sensitiveRedirectHeaders.contains(k.toLowerCase()),
          );
        }
        if (code == 303 ||
            ((code == 301 || code == 302) && currentMethod == 'POST')) {
          currentMethod = 'GET';
          currentBody = null;
        }
        currentUri = nextUri;
        continue;
      }

      final outHeaders = <String, List<String>>{};
      resp.headers.forEach((name, values) {
        outHeaders[name.toLowerCase()] = List<String>.from(values);
      });

      final stream = resp.data?.stream;
      if (stream == null) {
        return (
          status: code,
          headers: outHeaders,
          bytes: Uint8List(0),
          truncated: false,
        );
      }

      final builder = BytesBuilder(copy: false);
      final completer = Completer<({Uint8List bytes, bool truncated})>();
      StreamSubscription<Uint8List>? sub;
      Timer? timer;

      void finishWith(bool truncated) {
        if (completer.isCompleted) return;
        timer?.cancel();
        if (truncated && !cancelToken.isCancelled) {
          cancelToken.cancel('bounded_read_done');
        }
        completer.complete((bytes: builder.takeBytes(), truncated: truncated));
        if (sub != null) {
          unawaited(sub.cancel().catchError((Object _) {}));
        }
      }

      void failWith(Object error) {
        if (completer.isCompleted) return;
        timer?.cancel();
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('bounded_read_failed');
        }
        completer.completeError(error);
        if (sub != null) {
          unawaited(sub.cancel().catchError((Object _) {}));
        }
      }

      final streamRemaining = deadline.difference(DateTime.now());
      if (streamRemaining <= Duration.zero) {
        finishWith(false);
        throw const AppException(AppFailure.network, '请求超时，请检查网络后重试');
      }

      timer = Timer(streamRemaining, () {
        if (completer.isCompleted) return;
        if (allowPartial && builder.length > 0) {
          finishWith(true);
        } else {
          failWith(const AppException(AppFailure.network, '请求超时，请检查网络后重试'));
        }
      });

      sub = stream.listen(
        (chunk) {
          if (completer.isCompleted) return;
          final room = maxBytes - builder.length;
          if (chunk.length > room) {
            if (!allowPartial) {
              failWith(
                const _BridgeDeniedException(
                  'response_too_large',
                  '响应内容超出体积上限',
                ),
              );
              return;
            }
            if (room > 0) {
              builder.add(Uint8List.sublistView(chunk, 0, room));
            }
            finishWith(true);
          } else {
            builder.add(chunk);
          }
        },
        onError: (Object err, StackTrace st) {
          if (completer.isCompleted) return;
          timer?.cancel();
          if (allowPartial &&
              builder.length > 0 &&
              err is DioException &&
              (err.type == DioExceptionType.receiveTimeout ||
                  err.type == DioExceptionType.cancel)) {
            finishWith(true);
            return;
          }
          completer.completeError(err, st);
        },
        onDone: () {
          finishWith(false);
        },
        cancelOnError: true,
      );

      final result = await completer.future;
      return (
        status: code,
        headers: outHeaders,
        bytes: result.bytes,
        truncated: result.truncated,
      );
    }

    throw const _BridgeDeniedException('too_many_redirects', '重定向次数过多');
  }
}
