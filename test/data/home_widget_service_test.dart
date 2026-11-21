// P2-3：桌面小组件的 MethodChannel 契约（通道名/入参/失败降级）。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/widgets/home_widget_service.dart';
import 'package:tianqi/domain/widgets/home_widget_data.dart';

const HomeWidgetData kData = HomeWidgetData(
  cityName: '浙江·杭州',
  tempLabel: '16°C',
  conditionLabel: '阴',
  highLowLabel: '20°C / 10°C',
  updatedLabel: '14:20 更新',
  iconKey: 'overcast',
  isDay: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(kHomeWidgetChannel);
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('update 走约定通道并发送展示字段', () async {
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      seen = call;
      return true;
    });

    final bool ok = await const PlatformHomeWidgetService().update(kData);

    expect(ok, isTrue);
    expect(seen!.method, 'update');
    expect(seen!.arguments, kData.toChannelMap());
  });

  test('字段不完整时不写平台，保留上一次小组件内容', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls++;
      return true;
    });

    const HomeWidgetData incomplete = HomeWidgetData(
      cityName: '',
      tempLabel: '16°C',
      conditionLabel: '阴',
      highLowLabel: '',
      updatedLabel: '',
      iconKey: 'overcast',
      isDay: true,
    );
    final bool ok = await const PlatformHomeWidgetService().update(incomplete);

    expect(ok, isFalse);
    expect(calls, 0);
  });

  test('requestPin 传递 4×2 / 2×2 规格', () async {
    final List<Object?> arguments = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      arguments.add(call.arguments);
      return true;
    });

    const PlatformHomeWidgetService service = PlatformHomeWidgetService();
    expect(await service.requestPin(wide: true), isTrue);
    expect(await service.requestPin(wide: false), isTrue);

    expect(arguments, <Object?>[
      <String, Object>{'wide': true},
      <String, Object>{'wide': false},
    ]);
  });

  test('平台通道缺失/异常时安静失败，不影响主流程', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      throw PlatformException(code: 'boom');
    });

    const PlatformHomeWidgetService service = PlatformHomeWidgetService();
    expect(await service.update(kData), isFalse);
    expect(await service.requestPin(wide: true), isFalse);
    expect(await service.isPinSupported(), isFalse);

    messenger.setMockMethodCallHandler(channel, null);
    expect(await service.update(kData), isFalse);
    expect(await service.isPinSupported(), isFalse);
  });
}
