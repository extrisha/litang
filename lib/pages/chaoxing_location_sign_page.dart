import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/app_exception.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/geo/coordinate_utils.dart';
import '../data/geo/radar_location.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_toast.dart';
import 'simple_web_page.dart';

/// 学习通位置签到原生页：取本机定位转 GCJ-02 → 比对目标范围 → `stuSignajax` 提交。
class ChaoxingLocationSignPage extends StatefulWidget {
  const ChaoxingLocationSignPage({
    super.key,
    required this.activity,
    required this.client,
    required this.detail,
    required this.fallbackUrl,
  });

  final ChaoxingActivity activity;
  final ChaoxingClient client;
  final ChaoxingSignDetail detail;
  final String fallbackUrl;

  @override
  State<ChaoxingLocationSignPage> createState() =>
      _ChaoxingLocationSignPageState();
}

class _ChaoxingLocationSignPageState extends State<ChaoxingLocationSignPage> {
  bool _locating = false;
  bool _submitting = false;
  String? _locateError;
  double? _gcjLat;
  double? _gcjLng;
  double? _accuracy;
  double? _distanceMeters;

  @override
  void initState() {
    super.initState();
    unawaited(_locate());
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locateError = null;
    });
    try {
      final result = await RadarLocationService.instance.locate(prompt: true);
      if (!mounted) return;
      final loc = result.location;
      if (loc == null) {
        setState(() {
          _locateError = result.message ?? '定位失败，请检查定位权限后重试';
        });
        return;
      }
      final (lat, lng) = CoordinateUtils.wgs84ToGcj02(
        loc.latitude,
        loc.longitude,
      );
      final targetLat = widget.detail.locationLatitude;
      final targetLng = widget.detail.locationLongitude;
      final dist = (targetLat != null && targetLng != null)
          ? CoordinateUtils.distanceMeters(lat, lng, targetLat, targetLng)
          : null;
      setState(() {
        _gcjLat = lat;
        _gcjLng = lng;
        _accuracy = loc.accuracy;
        _distanceMeters = dist;
      });
    } catch (e) {
      debugPrint('[sign] 位置签到定位失败: $e');
      if (mounted) {
        setState(() => _locateError = '定位失败，请检查定位权限后重试');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _submit() async {
    final lat = _gcjLat;
    final lng = _gcjLng;
    if (lat == null || lng == null || _submitting) return;
    setState(() => _submitting = true);
    try {
      final result = await widget.client.submitGeneralSign(
        activeId: widget.activity.id,
        latitude: lat,
        longitude: lng,
        address: widget.detail.locationText,
      );
      if (!mounted) return;
      AppToast.show(context, result.message);
      if (result.success) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      debugPrint('[sign] 学习通位置签到失败: $e');
      if (mounted) {
        AppToast.show(
          context,
          AppException.messageOf(e, fallback: '签到失败，请检查网络后重试'),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openWebFallback() async {
    await Navigator.of(context).pushReplacement(
      appRoute<void>(
        (_) => SimpleWebPage(
          title: '${widget.activity.courseName} · 签到',
          url: widget.fallbackUrl,
          cookies: widget.client.jar.cookies,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final detail = widget.detail;
    final range = detail.locationRange;
    final dist = _distanceMeters;
    final inRange = dist == null || range == null || dist <= range;

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text('${widget.activity.courseName} · 位置签到'),
        actions: <Widget>[
          TextButton(
            onPressed: _submitting ? null : _openWebFallback,
            child: const Text('网页签'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppCard(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.activity.name,
                      style: TextStyle(
                        fontSize: AppType.subhead,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    if (detail.locationText.isNotEmpty) ...<Widget>[
                      const SizedBox(height: AppSpace.sm),
                      Text(
                        '目标位置：${detail.locationText}',
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                    if (range != null) ...<Widget>[
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        '允许范围：±${range.round()} 米',
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.md),
              AppCard(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: _locating
                    ? Row(
                        children: <Widget>[
                          const AppSpinner.inline(),
                          const SizedBox(width: AppSpace.sm),
                          Text(
                            '正在获取当前定位…',
                            style: TextStyle(
                              fontSize: AppType.footnote,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      )
                    : _locateError != null
                    ? Text(
                        _locateError!,
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.danger,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '当前坐标（GCJ-02）：'
                            '${_gcjLat!.toStringAsFixed(6)}, '
                            '${_gcjLng!.toStringAsFixed(6)}',
                            style: TextStyle(
                              fontSize: AppType.footnote,
                              color: p.textPrimary,
                            ),
                          ),
                          if (_accuracy != null) ...<Widget>[
                            const SizedBox(height: AppSpace.xs),
                            Text(
                              '定位精度：±${_accuracy!.round()} 米',
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                          if (dist != null) ...<Widget>[
                            const SizedBox(height: AppSpace.xs),
                            Text(
                              '距目标：${dist.round()} 米'
                              '${inRange ? '（在范围内）' : '（可能超出范围）'}',
                              style: TextStyle(
                                fontSize: AppType.footnote,
                                color: inRange ? p.successText : p.warningText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _locating || _submitting ? null : _locate,
                icon: const Icon(PhosphorIconsRegular.crosshair, size: 18),
                label: const Text('重新定位'),
              ),
              const SizedBox(height: AppSpace.sm),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: p.usstRed,
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                ),
                onPressed:
                    !_locating &&
                        !_submitting &&
                        _gcjLat != null &&
                        _gcjLng != null
                    ? _submit
                    : null,
                child: _submitting
                    ? const AppSpinner.onBrand()
                    : const Text('提交位置签到'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
