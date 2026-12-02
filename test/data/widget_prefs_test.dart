// 1.8.0：后台直写小组件 prefs 的键名契约。
//
// 这里不做「有没有写成功」的集成测试（那要真机），而是钉死**键名**：
// 后台写进 `weather_widget` 的这 8 个键，原生 `WeatherWidgetStore.read()`
// 逐字读同一批。任何一边改了名字，桌面上就会出现「温度更新了、天气还是昨天」
// 这种半新半旧的状态——而且只会在真机上被看见，单测完全抓不到。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/widgets/widget_prefs.dart';
import 'package:tianqi/domain/widgets/home_widget_data.dart';

/// 原生侧读的键名，直接从 Kotlin 源里读出来，避免两处手抄。
Set<String> nativeKeys() {
  final File file = File(
    'android/app/src/main/kotlin/com/qinglan/weather/WeatherWidgetStore.kt',
  );
  expect(file.existsSync(), isTrue, reason: '找不到原生 WeatherWidgetStore.kt');
  final String src = file.readAsStringSync();
  // 形如 `private const val KEY_CITY = "city"`
  final RegExp pattern = RegExp(r'KEY_[A-Z_]+\s*=\s*"([^"]+)"');
  return <String>{
    for (final RegExpMatch m in pattern.allMatches(src)) m.group(1)!,
  };
}

void main() {
  group('键名与原生逐字一致', () {
    test('Dart 侧 8 个键全都出现在 WeatherWidgetStore.kt 里', () {
      final Set<String> native = nativeKeys();
      expect(native, isNotEmpty);
      expect(
        <String>{
          kWidgetKeyCity,
          kWidgetKeyTemp,
          kWidgetKeyCondition,
          kWidgetKeyHighLow,
          kWidgetKeyUpdated,
          kWidgetKeyIcon,
          kWidgetKeyIsDay,
          kWidgetKeyUpdatedAtMillis,
        }.difference(native),
        isEmpty,
        reason: '这些键原生侧没有读，写进去等于没写',
      );
    });

    test('原生读的键也都由 Dart 写（不漏键）', () {
      final Set<String> native = nativeKeys();
      expect(
        native.difference(<String>{
          kWidgetKeyCity,
          kWidgetKeyTemp,
          kWidgetKeyCondition,
          kWidgetKeyHighLow,
          kWidgetKeyUpdated,
          kWidgetKeyIcon,
          kWidgetKeyIsDay,
          kWidgetKeyUpdatedAtMillis,
        }),
        isEmpty,
        reason: '原生读了但 Dart 不写的键会一直是默认值',
      );
    });

    test('prefs 文件名与原生 PREFS 常量一致', () {
      final String src = File(
        'android/app/src/main/kotlin/com/qinglan/weather/WeatherWidgetStore.kt',
      ).readAsStringSync();
      expect(src, contains('"weather_widget"'));
      expect(kWidgetPrefsFile, 'weather_widget');
    });
  });

  group('通道映射与 prefs 映射键集合一致', () {
    test('toChannelMap 的键 == 后台 prefs 的字符串键', () {
      const HomeWidgetData data = HomeWidgetData(
        cityName: '杭州',
        tempLabel: '16°C',
        conditionLabel: '阴',
        highLowLabel: '20°C / 10°C',
        updatedLabel: '10:00',
        iconKey: 'cloudy',
        isDay: true,
      );
      expect(
        data.toChannelMap().keys.toSet(),
        <String>{
          kWidgetKeyCity,
          kWidgetKeyTemp,
          kWidgetKeyCondition,
          kWidgetKeyHighLow,
          kWidgetKeyUpdated,
          kWidgetKeyIcon,
          kWidgetKeyIsDay,
        },
      );
    });

    test('isDay 走 1/0 字符串（原生的 clean() 只认字符串）', () {
      const HomeWidgetData day = HomeWidgetData(
        cityName: 'a',
        tempLabel: 'b',
        conditionLabel: 'c',
        highLowLabel: 'd',
        updatedLabel: 'e',
        iconKey: 'clear',
        isDay: true,
      );
      const HomeWidgetData night = HomeWidgetData(
        cityName: 'a',
        tempLabel: 'b',
        conditionLabel: 'c',
        highLowLabel: 'd',
        updatedLabel: 'e',
        iconKey: 'clear',
        isDay: false,
      );
      expect(day.toChannelMap()[kWidgetKeyIsDay], '1');
      expect(night.toChannelMap()[kWidgetKeyIsDay], '0');
    });
  });
}
