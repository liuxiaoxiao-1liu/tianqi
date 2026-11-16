// 全局路由观察者：主屏据此在二级页面覆盖时暂停场景动画。
import '../material.dart';

final RouteObserver<PageRoute<dynamic>> appRouteObserver =
    RouteObserver<PageRoute<dynamic>>();
