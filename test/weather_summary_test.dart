import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/services/weather_service.dart';

/// 造一份中国天气网风格的响应。
Map<String, dynamic> cma({
  int dayCode = 0,
  int nightCode = 0,
  String dayText = '晴',
  String nightText = '晴',
  num? high = 19,
  num? low = 14,
}) {
  return <String, dynamic>{
    'msg': 'success',
    'code': 0,
    'data': <String, dynamic>{
      'daily': <Map<String, dynamic>>[
        <String, dynamic>{
          'date': '2026/11/14',
          'high': high,
          'low': low,
          'dayText': dayText,
          'dayCode': dayCode,
          'nightText': nightText,
          'nightCode': nightCode,
        },
      ],
      'now': <String, dynamic>{'temperature': 17.8},
    },
  };
}

void main() {
  group('中国天气网解析', () {
    test('白天有雨：今日小雨 + 带伞 + 高低温', () {
      final summary = WeatherService.parseCma(
        cma(dayCode: 7, dayText: '小雨', high: 19, low: 14),
      );
      expect(summary.hasRainOrSnow, isTrue);
      expect(summary.rainTimeWindow, '今日小雨');
      expect(summary.umbrellaAdvice, '带伞');
      expect(summary.tempRange, '14° ~ 19°C');
      expect(summary.iconType, 'rain');
      expect(summary.isFallback, isFalse);
    });

    test('只有夜间有雨：提示「夜间小雨」和稍后带伞', () {
      final summary = WeatherService.parseCma(
        cma(nightCode: 7, nightText: '小雨', dayCode: 1, dayText: '多云'),
      );
      expect(summary.rainTimeWindow, '夜间小雨');
      expect(summary.umbrellaAdvice, '稍后带伞');
      expect(summary.hasRainOrSnow, isTrue);
    });

    test('全天无雨：不提示带伞', () {
      final summary = WeatherService.parseCma(
        cma(dayCode: 0, dayText: '晴', nightCode: 0, nightText: '晴'),
      );
      expect(summary.hasRainOrSnow, isFalse);
      expect(summary.rainTimeWindow, '今日全天无雨');
      expect(summary.umbrellaAdvice, isEmpty);
      expect(summary.iconType, 'sunny');
    });

    test('降雪走 snow 图标', () {
      final summary = WeatherService.parseCma(
        cma(dayCode: 14, dayText: '小雪'),
      );
      expect(summary.iconType, 'snow');
      expect(summary.rainTimeWindow, '今日小雪');
    });

    test('高低温缺失时给占位而不是崩', () {
      final summary = WeatherService.parseCma(cma(high: null, low: null));
      expect(summary.tempRange, '--° ~ --°C');
    });

    test('没有 daily 时抛错，让调用方保留旧数据', () {
      expect(
        () => WeatherService.parseCma(<String, dynamic>{
          'code': 0,
          'data': <String, dynamic>{'daily': <dynamic>[]},
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('缺 data 时抛错', () {
      expect(
        () => WeatherService.parseCma(<String, dynamic>{'code': 0}),
        throwsA(isA<FormatException>()),
      );
    });

    test('code 非 0 时抛错', () {
      expect(
        () => WeatherService.parseCma(<String, dynamic>{'code': 400}),
        throwsA(isA<Exception>()),
      );
    });

    test('降水码集合覆盖雨雪，不含晴/阴/雾', () {
      for (final code in <int>[3, 7, 8, 13, 16, 19]) {
        expect(WeatherService.isCmaWet(code), isTrue, reason: 'code=$code');
      }
      for (final code in <int>[0, 1, 2, 18, 29, 30]) {
        expect(WeatherService.isCmaWet(code), isFalse, reason: 'code=$code');
      }
    });
  });
}
