// 设置项（含写实场景开关）的序列化与相等性：
// 老数据缺 key 时默认开写实背景；设置没变时不应该触发整棵树重建。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/units.dart';
import 'package:tianqi/domain/models/settings.dart';

void main() {
  group('写实场景背景开关', () {
    test('默认开', () {
      expect(const AppSettings().sceneBackground, isTrue);
    });

    test('copyWith 能单独关掉，其他字段不动', () {
      const before = AppSettings(refreshIntervalMinutes: 30);
      final after = before.copyWith(sceneBackground: false);
      expect(after.sceneBackground, isFalse);
      expect(after.refreshIntervalMinutes, 30);
      expect(after, isNot(before));
    });

    test('toJson / fromJson 往返（关掉的开关不会被读回 true）', () {
      const settings = AppSettings(
        sceneBackground: false,
        reduceMotion: true,
        units: UnitSet.imperial,
      );
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored, settings);
      expect(restored.sceneBackground, isFalse);
      expect(restored.units, UnitSet.imperial);
    });
  });

  group('老版本数据（缺 sceneBackground key）', () {
    test('缺 key 时按默认开处理（不然用户升级后背景突然变白）', () {
      final json = const AppSettings().toJson()..remove('sceneBackground');
      expect(AppSettings.fromJson(json).sceneBackground, isTrue);
    });

    test('空 map 全部走默认值', () {
      final settings = AppSettings.fromJson(const <String, dynamic>{});
      expect(settings, const AppSettings());
    });
  });

  group('值相等', () {
    test('字段相同即相等，hashCode 一致', () {
      const a = AppSettings(sceneBackground: false);
      const b = AppSettings(sceneBackground: false);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('任一字段不同就不相等', () {
      expect(const AppSettings(), isNot(const AppSettings(sceneBackground: false)));
      expect(
        const AppSettings(),
        isNot(const AppSettings(showRealtimeAqi: true)),
      );
      expect(const AppSettings(), isNot(const AppSettings(units: UnitSet.imperial)));
    });
  });
}
