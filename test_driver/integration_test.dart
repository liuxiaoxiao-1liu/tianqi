// profile 模式跑 integration_test 时需要它：
//   flutter drive --profile -d <serial> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_test.dart
// `flutter test` 不需要 driver；只有 `flutter drive` 路径会从这里启动 host 端驱动。

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver();
