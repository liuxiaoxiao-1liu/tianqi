#!/usr/bin/env bash
# 本机 Flutter SDK 在工作区外且只读：flutter 启动脚本会写 bin/cache/engine.stamp，
# 在沙箱下必然失败（只读文件系统）。这里在 /tmp 建一个**可写**的 SDK 镜像
# （dart-sdk / artifacts / pkg 等大目录用符号链接，只复制小体积 stamp），
# 然后直接调用 flutter_tools.snapshot，跳过启动脚本的 stamp 写入与锁。
#
# 用法：bash test/support/run_flutter_test.sh test/core test/domain ...
set -euo pipefail
W="${FLUTTER_MIRROR:-/tmp/flroot}"
REAL="$HOME/.local/share/flutter"
rm -rf "$W"
mkdir -p "$W/bin/cache"
ln -s "$REAL/bin/internal" "$W/bin/internal"
ln -s "$REAL/packages" "$W/packages"
for d in dart-sdk artifacts flutter_web_sdk pkg; do ln -s "$REAL/bin/cache/$d" "$W/bin/cache/$d"; done
ln -s "$REAL/bin/cache/flutter_tools.snapshot" "$W/bin/cache/flutter_tools.snapshot"
cp "$REAL"/bin/cache/*.stamp "$W/bin/cache/"
cp "$REAL/bin/cache/engine.realm" "$REAL/bin/cache/engine_stamp.json" \
   "$REAL/bin/cache/flutter.version.json" "$W/bin/cache/" 2>/dev/null || true
export FLUTTER_ROOT="$W"
export PUB_CACHE="$HOME/.pub-cache"
export FLUTTER_SUPPRESS_ANALYTICS=true
export DART_SUPPRESS_ANALYTICS=true
exec "$W/bin/cache/dart-sdk/bin/dart" \
  --packages="$W/packages/flutter_tools/.dart_tool/package_config.json" \
  "$W/bin/cache/flutter_tools.snapshot" \
  --no-version-check --suppress-analytics test --no-pub "$@"
