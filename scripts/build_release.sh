#!/usr/bin/env bash
# release 构建：按 ABI 拆分，单 ABI ≤ 25MB（E-01）
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

# 和风天气是唯一数据源：发布包必须注入 Host/Key（tool/qweather.env 不入库）。
if [[ -f tool/qweather.env ]]; then
  # shellcheck disable=SC1091
  source tool/qweather.env
fi
: "${QWEATHER_HOST:?缺少 QWEATHER_HOST（见 tool/qweather.env.example）}"
: "${QWEATHER_KEY:?缺少 QWEATHER_KEY（见 tool/qweather.env.example）}"

flutter build apk --release --split-per-abi --target-platform android-arm64,android-arm \
  --dart-define=QWEATHER_HOST="$QWEATHER_HOST" \
  --dart-define=QWEATHER_KEY="$QWEATHER_KEY"
echo
echo "产物："
ls -lh build/app/outputs/flutter-apk/*.apk 2>/dev/null || true
echo
echo "体积分析（可选）：flutter build apk --analyze-size --target-platform android-arm64"
