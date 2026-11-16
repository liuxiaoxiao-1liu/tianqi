#!/usr/bin/env bash
# 一键质量门禁：E-08 依赖检查 + 静态分析 + 单元测试（设计文档 §8.4）
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

echo "== E-08 依赖层次检测 =="
"$HOME/.local/share/flutter/bin/cache/dart-sdk/bin/dart" run tool/layer_check.dart
"$HOME/.local/share/flutter/bin/cache/dart-sdk/bin/dart" run tool/layer_check.dart --self-test

echo "== dart analyze（零告警门槛）=="
flutter analyze

echo "== flutter test =="
flutter test "$@"

echo "== 全部通过 =="
