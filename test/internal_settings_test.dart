import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/internal/internal_settings.dart';

void main() {
  test('默认值：内部测试与地图采样均关闭', () {
    const settings = InternalSettings();
    expect(settings.enabled, isFalse);
    expect(settings.mapSurvey, isFalse);
    expect(settings.mapSurveyEnabled, isFalse);
  });

  test('mapSurvey 仅在 enabled 与 mapSurvey 同时为 true 时生效', () {
    const onlyFlag = InternalSettings(enabled: false, mapSurvey: true);
    expect(onlyFlag.mapSurveyEnabled, isFalse);

    const active = InternalSettings(enabled: true, mapSurvey: true);
    expect(active.mapSurveyEnabled, isTrue);

    final restored = InternalSettings.fromJson(active.toJson());
    expect(restored, active);
    expect(restored.mapSurveyEnabled, isTrue);
  });

  test('fromJson 兼容忽略旧版签到字段', () {
    final restored = InternalSettings.fromJson(<String, dynamic>{
      'enabled': true,
      'monitor': true,
      'autoSign': true,
      'radarMode': 'teacher',
      'mapSurvey': true,
    });
    expect(restored.enabled, isTrue);
    expect(restored.mapSurvey, isTrue);
  });

  test('setEnabled(false) 同步关闭 mapSurvey', () async {
    InternalMode.instance.debugReset();
    InternalMode.instance.debugSet(
      const InternalSettings(enabled: true, mapSurvey: true),
    );
    await InternalMode.instance.setEnabled(false);
    expect(InternalMode.instance.settings.value.enabled, isFalse);
    expect(InternalMode.instance.settings.value.mapSurvey, isFalse);
    InternalMode.instance.debugReset();
  });
}
