// 测试用桌面小组件实现：记录调用，不触碰平台通道。
import 'package:tianqi/data/widgets/home_widget_service.dart';
import 'package:tianqi/domain/widgets/home_widget_data.dart';

class FakeHomeWidgetService implements HomeWidgetService {
  FakeHomeWidgetService({this.pinResult = true, this.hasWidgetsValue = false});

  bool pinResult;

  /// 桌面上是否已有小组件实例（1.8.0：决定后台任务要不要留着）。
  bool hasWidgetsValue;

  final List<HomeWidgetData> updates = <HomeWidgetData>[];
  final List<bool> pinRequests = <bool>[];

  HomeWidgetData? get last => updates.isEmpty ? null : updates.last;

  @override
  Future<bool> update(HomeWidgetData data) async {
    updates.add(data);
    return true;
  }

  @override
  Future<bool> requestPin({required bool wide}) async {
    pinRequests.add(wide);
    return pinResult;
  }

  @override
  Future<bool> isPinSupported() async => pinResult;

  @override
  Future<bool> hasWidgets() async => hasWidgetsValue;
}
