#!/usr/bin/env bash
# 一键质量门禁：E-08 依赖检查 + 静态分析 + 单元测试（docs/README.md ）
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

echo "== E-08 依赖层次检测 =="
"$HOME/.local/share/flutter/bin/cache/dart-sdk/bin/dart" run tool/layer_check.dart
"$HOME/.local/share/flutter/bin/cache/dart-sdk/bin/dart" run tool/layer_check.dart --self-test

echo "== P4-2 文档/代码一致性 =="
bash scripts/check_docs.sh
# 门禁自测：每个检测函数必须仍能检出预期违规（防规则漂移/门禁退化）
bash scripts/check_docs.sh --self-test

echo "== dart analyze（零告警门槛）=="
flutter analyze

echo "== flutter test =="
flutter test "$@"

echo "== 全部通过 =="
