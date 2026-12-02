#!/usr/bin/env bash
# release 构建：按 ABI 拆分，单 ABI ≤ 25MB（E-01）
#
# 凭据模式（P0-7，现行 = 直连 + 和风官方「Android 应用限制」）：
#   发布：scripts/build_release.sh
#     → 需要 QWEATHER_HOST + QWEATHER_KEY。Key 会被编译进 libapp.so，但和风控制台按
#       「包名 + 签名证书 SHA-1」做了白名单（请求头 X-Android-Package-Name / X-Android-Cert），
#       别人提取出 Key 装进自己的 APK 也用不了。
#   备选（可选启用，见 docs/04-后端.md）：QWEATHER_PROXY=https://... scripts/build_release.sh
#     → APK 里没有 API KEY，但要自己养一台常在线服务器 + 续期证书，个人自用不划算。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

if [[ -f tool/qweather.env ]]; then
  # shellcheck disable=SC1091
  source tool/qweather.env
fi

: "${QWEATHER_HOST:?缺少 QWEATHER_HOST（见 tool/qweather.env.example）}"

DEFINES=(--dart-define=QWEATHER_HOST="$QWEATHER_HOST")
if [[ -n ${QWEATHER_PROXY:-} ]]; then
  DEFINES+=(--dart-define=QWEATHER_PROXY="$QWEATHER_PROXY")
  echo "凭据模式：转发层（APK 不含 API KEY）"
else
  : "${QWEATHER_KEY:?缺少 QWEATHER_KEY（见 tool/qweather.env.example）}"
  DEFINES+=(--dart-define=QWEATHER_KEY="$QWEATHER_KEY")
  echo "凭据模式：直连和风 + Android 应用限制（包名/签名白名单，发布用这个）"
fi

# 正式签名凭据由 android/key.properties 提供（不入库）。
# 这里必须 fail-fast：静默回落到 debug 签名的包一旦被提审，会被商店拒绝，代价远大于一次构建失败。
if [[ ! -f android/key.properties ]]; then
  echo "错误：android/key.properties 缺失，拒绝构建 release 包。" >&2
  echo "      发布包必须用正式证书签名（见 docs/07 P0-1）。" >&2
  exit 1
fi

flutter build apk --release --split-per-abi --target-platform android-arm64,android-arm \
  "${DEFINES[@]}"
echo
echo "产物："
ls -lh build/app/outputs/flutter-apk/*.apk 2>/dev/null || true
echo
echo "体积分析（可选）：flutter build apk --analyze-size --target-platform android-arm64"
