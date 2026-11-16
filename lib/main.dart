// 应用入口：初始化时区数据库（T-01 需要 tzdb）后启动 Riverpod + 应用。
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  tz_data.initializeTimeZones();
  runApp(const ProviderScope(child: WeatherApp()));
}
