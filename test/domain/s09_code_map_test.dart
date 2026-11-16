// S-09 天气现象码映射（05 §S-09）。
//
// 断言：码表全量遍历不抛；文字二级匹配各分支；未知码 → null；
// 反向映射不得出现两个 WMO 码指向同一源码（ambiguousWmoCodes 为空）。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/domain/provider/s09_code_map.dart';
import 'package:tianqi/domain/weather/w01_wmo.dart';

void main() {
  group('S-09 码表遍历', () {
    test('qweather 码表全量遍历不抛异常，且都能查到同一个值', () {
      final table = qweatherCodeMap.table;
      expect(table, isNotEmpty);
      table.forEach((code, wmo) {
        expect(qweatherCodeMap.wmoOf(code), wmo);
        expect(ProviderCodeMap.fromText(''), isNull);
      });
    });

    test('未命中的码 → null（交给文字二级匹配）', () {
      expect(qweatherCodeMap.wmoOf('999'), isNull);
      expect(qweatherCodeMap.wmoOf(''), isNull);
    });

    test('映射结果都是合法 WMO 码（0–99 且 W-01 能识别）', () {
      qweatherCodeMap.table.forEach((code, wmo) {
        expect(wmo, inInclusiveRange(0, 99), reason: code);
        expect(weatherKindOf(wmo), isNotNull);
      });
    });

    test('高频码抽查：晴 100→0、中雨 306→63、大雪 402→75、雾 501→45', () {
      expect(qweatherCodeMap.wmoOf('100'), 0);
      expect(qweatherCodeMap.wmoOf('306'), 63);
      expect(qweatherCodeMap.wmoOf('402'), 75);
      expect(qweatherCodeMap.wmoOf('501'), 45);
    });
  });

  group('S-09 文字二级匹配（各分支）', () {
    test('含雷 → 95', () => expect(ProviderCodeMap.fromText('雷阵雨'), 95));
    test('含雪且含阵 → 85', () => expect(ProviderCodeMap.fromText('阵雪'), 85));
    test('含雪 → 71', () => expect(ProviderCodeMap.fromText('小雪'), 71));
    test('含冻雨 → 66', () => expect(ProviderCodeMap.fromText('冻雨'), 66));
    test('含雾 → 45', () => expect(ProviderCodeMap.fromText('大雾'), 45));
    test('含霾 → 45', () => expect(ProviderCodeMap.fromText('霾'), 45));
    test('含沙尘 → 45', () => expect(ProviderCodeMap.fromText('沙尘暴'), 45));
    test('含阵雨 → 80', () => expect(ProviderCodeMap.fromText('强阵雨'), 80));
    test('含雨 → 61', () => expect(ProviderCodeMap.fromText('小雨'), 61));
    test('含阴 → 3', () => expect(ProviderCodeMap.fromText('阴'), 3));
    test('含多云 → 2', () => expect(ProviderCodeMap.fromText('多云'), 2));
    test('含晴 → 0', () => expect(ProviderCodeMap.fromText('晴'), 0));

    test('未知文字 → null（不猜）', () {
      expect(ProviderCodeMap.fromText('龙卷风'), isNull);
      expect(ProviderCodeMap.fromText('--'), isNull);
      expect(ProviderCodeMap.fromText(''), isNull);
      expect(ProviderCodeMap.fromText('   '), isNull);
    });

    test('优先级：雷 > 雪 > 冻雨 > 雾 > 阵雨 > 雨 > 阴 > 多云 > 晴', () {
      expect(ProviderCodeMap.fromText('雷阵雨转多云'), 95);
      expect(ProviderCodeMap.fromText('雨夹雪'), 71);
      expect(ProviderCodeMap.fromText('冻雨转小雨'), 66);
      expect(ProviderCodeMap.fromText('阵雨转晴'), 80);
      expect(ProviderCodeMap.fromText('多云转晴'), 2);
    });
  });

  group('S-09 resolve 的一级/二级顺序', () {
    test('码表命中优先于文字', () {
      expect(qweatherCodeMap.resolve(providerCode: '100', weatherText: '大雨'), 0);
    });

    test('码未命中 → 用文字', () {
      expect(qweatherCodeMap.resolve(providerCode: '999', weatherText: '中雨'), 61);
    });

    test('两者都不命中 → null', () {
      expect(qweatherCodeMap.resolve(providerCode: '999', weatherText: '龙卷风'), isNull);
      expect(qweatherCodeMap.resolve(), isNull);
    });

    test('只有文字也能解析', () {
      expect(qweatherCodeMap.resolve(weatherText: '雷阵雨'), 95);
    });
  });

  group('S-09 可逆校验', () {
    test('qweather 码表不得出现两个源码指向同一 WMO（ambiguousWmoCodes 为空）', () {
      // 手册 S-09 约束：「反向映射不得出现两个 WMO 码指向同一源码（会掩盖数据错误）」
      expect(qweatherCodeMap.ambiguousWmoCodes(), isEmpty);
    });

    test('真正的一码多源会被检出', () {
      final bad = ProviderCodeMap(providerId: 'x', codeToWmo: const {'a': 61, 'b': 61});
      expect(bad.ambiguousWmoCodes(), {61});
    });

    test('composite: 前缀的复合码允许一码多义', () {
      final ok = ProviderCodeMap(
        providerId: 'x',
        codeToWmo: const {'a': 61, 'composite:小雨转阴': 61},
      );
      expect(ok.ambiguousWmoCodes(), isEmpty);
    });

    test('干净码表 → 空集', () {
      final clean = ProviderCodeMap(providerId: 'x', codeToWmo: const {'a': 0, 'b': 61});
      expect(clean.ambiguousWmoCodes(), isEmpty);
    });
  });
}
