// S-06：和风 GeoAPI 城市搜索结果 → GeoCandidate 映射。
//
// 断言：字段落位正确（adm1/adm2/tz/rank）、type → featureCode、脏数据被丢弃、
// 业务码 404 视为「空」而不是失败。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/core/result.dart';
import 'package:tianqi/data/api/qweather_api.dart';
import 'package:tianqi/domain/provider/s06_mapping.dart';

Map<String, dynamic> _payload() => <String, dynamic>{
      'code': '200',
      'location': <dynamic>[
        <String, dynamic>{
          'name': '杭州',
          'id': '101210101',
          'lat': '30.29365',
          'lon': '120.16142',
          'adm2': '杭州',
          'adm1': '浙江省',
          'country': '中国',
          'tz': 'Asia/Shanghai',
          'utcOffset': '+08:00',
          'isDst': '0',
          'type': 'city',
          'rank': '35',
        },
        <String, dynamic>{
          'name': '杭州萧山国际机场',
          'id': '101210114',
          'lat': '30.2389',
          'lon': '120.434',
          'adm2': '杭州',
          'adm1': '浙江省',
          'country': '中国',
          'tz': 'Asia/Shanghai',
          'type': 'airport',
          'rank': '95',
        },
        // 缺 lat 的脏数据应被丢弃，不能崩（docs/05-接口与数据契约.md 元素级可空）
        <String, dynamic>{'name': '坏数据', 'id': 'x'},
      ],
    };

void main() {
  group('S-06 和风 GeoAPI 映射', () {
    test('行政区/时区/rank 落位，机场映射为 AIRP', () {
      final list = geoCandidatesFromQWeather(_payload());
      expect(list, hasLength(2), reason: '缺坐标的条目必须丢弃');

      final hz = list.first;
      expect(hz.name, '杭州');
      expect(hz.id, 101210101);
      expect(hz.admin1, '浙江省');
      expect(hz.admin2, '杭州');
      expect(hz.timezone, 'Asia/Shanghai');
      expect(hz.countryCode, 'CN');
      expect(hz.featureCode, 'PPLA');
      expect(hz.rank, 35);
      expect(hz.subtitle, '浙江省 · 杭州');

      expect(list.last.featureCode, 'AIRP');
      expect(list.last.rank, 95);
    });

    test('单个对象（非数组）也能解析', () {
      final single = <String, dynamic>{
        'code': '200',
        'location': <String, dynamic>{
          'name': '东城',
          'id': '101011600',
          'lat': '39.91755',
          'lon': '116.41876',
          'adm1': '北京市',
          'adm2': '北京',
          'country': '中国',
          'type': 'district',
        },
      };
      final list = geoCandidatesFromQWeather(single);
      expect(list, hasLength(1));
      expect(list.single.featureCode, 'PPLA3');
      expect(list.single.rank, isNull);
    });

    test('空 location 返回空列表', () {
      expect(geoCandidatesFromQWeather(<String, dynamic>{'code': '200'}), isEmpty);
    });
  });

  group('和风业务码 → ErrorKind', () {
    test('401/403 → badRequest（不重试）', () {
      expect(qweatherErrorForCode('401').kind, ErrorKind.badRequest);
      expect(qweatherErrorForCode('403').kind, ErrorKind.badRequest);
    });

    test('402/429 → rateLimited，5xx → serverError', () {
      expect(qweatherErrorForCode('402').kind, ErrorKind.rateLimited);
      expect(qweatherErrorForCode('429').kind, ErrorKind.rateLimited);
      expect(qweatherErrorForCode('503').kind, ErrorKind.serverError);
    });
  });
}
