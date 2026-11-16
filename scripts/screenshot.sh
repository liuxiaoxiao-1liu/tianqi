#!/usr/bin/env bash
# P4-6 截图管线：用真机 `adb exec-out screencap` 出图。
#
# 为什么不用坐标自动化：不同机型的分辨率、状态栏高度、字号档位都不同，
# 写死 `adb shell input tap X Y` 在另一台设备上必然点偏。这个脚本只负责
# 「截当前屏」，翻页由人在设备上手动操作；因此不依赖分辨率、不需要 uiautomator。
#
# 用法：
#   scripts/screenshot.sh --check                  # 只检查 adb 与设备，不截图
#   scripts/screenshot.sh --shot NAME              # 截当前屏 → docs/screenshots/NAME.png
#   scripts/screenshot.sh --out DIR --shot NAME    # 指定输出目录
#   scripts/screenshot.sh                          # 交互式：按提示逐屏截图
#   scripts/screenshot.sh --auto                   # 用 am start 拉起 App 回主屏后截 home.png
#   scripts/screenshot.sh --help
#
# 退出码约定：
#   --check  0 = 检查完成（「无设备」只作为一行提示，不算失败）；1 = adb 不可用
#   截图模式 0 = 成功；1 = 无设备/截图失败；2 = 参数错误
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd)
OUT_DIR="docs/screenshots"
APP_ID="${APP_ID:-com.qinglan.weather}"

# 交互式流程要截的屏（顺序即建议的浏览顺序）。
SCREENS=(home settings about cities search)
SCREEN_TITLES=(
  "主屏（当前城市 + 主温度）"
  "设置（单位/刷新/预算/数据来源）"
  "关于"
  "城市列表"
  "搜索"
)

ADB=""
SERIAL=""
SERIALS=()

usage() {
  cat <<EOF
P4-6 截图管线（bash + adb，不依赖坐标/分辨率）

用法：
  bash scripts/screenshot.sh --check                 只检查 adb 与设备，不截图
  bash scripts/screenshot.sh --shot NAME             截当前屏到 docs/screenshots/NAME.png
  bash scripts/screenshot.sh --out DIR --shot NAME   截到指定目录（相对路径按项目根解析）
  bash scripts/screenshot.sh                         交互式：手动切页，按回车逐张截图
  bash scripts/screenshot.sh --auto                  拉起 App 回主屏，截 home.png
  bash scripts/screenshot.sh --help                  显示本帮助

交互式步骤（不点击任何坐标）：
  1. 先在设备上把 App 切到目标页面；
  2. 回到终端按回车 → 截当前屏；
  3. 依次完成：主屏 → 设置 → 关于 → 城市 → 搜索；输入 s 跳过、q 退出。

前置条件：
  - 已安装 Android SDK Platform-Tools，adb 在 PATH 或 \$ANDROID_HOME/platform-tools 下；
  - 设备已连接且 \`adb devices\` 显示 device（模拟器/真机均可，真机需开 USB 调试）；
  - 调试包已安装（APP_ID=$APP_ID，可用环境变量 APP_ID=... 覆盖）。

示例：
  bash scripts/screenshot.sh --check
  bash scripts/screenshot.sh --shot 18-settings-new
  bash scripts/screenshot.sh --out /tmp/shots --shot home
EOF
}

usage_brief() {
  cat <<EOF
用法速查：
  --check / --shot NAME / --out DIR / --auto / 不带参数(交互式) / --help
  详见：bash scripts/screenshot.sh --help
EOF
}

die() {
  printf '✗ %s\n' "$1" >&2
  exit 2
}

find_adb() {
  local candidate
  if candidate=$(command -v adb 2>/dev/null) && [[ -n $candidate ]]; then
    printf '%s\n' "$candidate"
    return 0
  fi
  for candidate in \
    "${ANDROID_HOME:-}/platform-tools/adb" \
    "${ANDROID_SDK_ROOT:-}/platform-tools/adb" \
    "$HOME/.local/share/android-sdk/platform-tools/adb" \
    "$HOME/Android/Sdk/platform-tools/adb" \
    "$HOME/Library/Android/sdk/platform-tools/adb"; do
    if [[ -n $candidate && -x $candidate ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

adb_cmd() {
  if [[ -n $SERIAL ]]; then
    "$ADB" -s "$SERIAL" "$@"
  else
    "$ADB" "$@"
  fi
}

# 列出处于 device 状态的序列号，结果写进全局 SERIALS。
list_serials() {
  local out line
  SERIALS=()
  if ! out=$("$ADB" devices 2>&1); then
    ADB_DEVICES_ERR=$out
    return 1
  fi
  while IFS= read -r line; do
    if [[ $line =~ ^([^[:space:]]+)[[:space:]]+device$ ]]; then
      SERIALS+=("${BASH_REMATCH[1]}")
    fi
  done <<<"$out"
  return 0
}

# 选定唯一设备；无设备/多设备未指定时返回 1 并给出操作建议。
resolve_device() {
  if ! list_serials; then
    printf '✗ adb devices 执行失败：\n%s\n' "${ADB_DEVICES_ERR:-（无输出）}" >&2
    return 1
  fi
  local count=${#SERIALS[@]}
  if ((count == 0)); then
    echo "未检测到设备。"
    echo "  - 用 USB 连上手机，打开「开发者选项 → USB 调试」，并在手机上允许本机调试；"
    echo "  - 或启动一个 Android 模拟器；"
    echo "  - 然后重跑：bash scripts/screenshot.sh --check"
    return 1
  fi
  if ((count > 1)); then
    if [[ -n ${ANDROID_SERIAL:-} ]]; then
      SERIAL=$ANDROID_SERIAL
      echo "检测到 $count 台设备，按 ANDROID_SERIAL=$SERIAL 使用。"
      return 0
    fi
    echo "检测到 $count 台设备，请用 ANDROID_SERIAL 指定一台："
    printf '  %s\n' "${SERIALS[@]}"
    return 1
  fi
  SERIAL=${SERIALS[0]}
  echo "使用设备：$SERIAL"
  return 0
}

valid_name() {
  local name=$1
  [[ -n $name ]] || return 1
  [[ $name == "." || $name == ".." ]] && return 1
  [[ $name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

# 截当前屏到 $OUT_DIR/<name>.png
capture() {
  local name=$1 file
  if ! valid_name "$name"; then
    printf '  ✗ 非法文件名：%s（只允许字母、数字、点、下划线、连字符）\n' "$name" >&2
    return 2
  fi
  file="$OUT_DIR/$name.png"
  mkdir -p "$OUT_DIR" || return 1
  if ! adb_cmd exec-out screencap -p >"$file"; then
    rm -f "$file"
    printf '  ✗ 截图失败：%s\n' "$name" >&2
    return 1
  fi
  if [[ ! -s $file ]]; then
    rm -f "$file"
    printf '  ✗ 截图失败（空文件）：%s\n' "$name" >&2
    return 1
  fi
  printf '  ✓ %s\n' "$file"
  return 0
}

launch_home() {
  echo "拉起 $APP_ID 回主屏…"
  if ! adb_cmd shell am start -W -n "$APP_ID/.MainActivity" >/dev/null 2>&1; then
    # 兜底：部分 ROM 的 Activity 名不一致，用 LAUNCHER intent 启动。
    if ! adb_cmd shell monkey -p "$APP_ID" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; then
      printf '  ✗ 无法启动 %s（可能未安装调试包）\n' "$APP_ID" >&2
      return 1
    fi
  fi
  # am start -W 只等到窗口出现；留一点时间让首屏渲染/读取缓存。
  sleep 2
  return 0
}

interactive() {
  echo "交互式截图：共 ${#SCREENS[@]} 屏，脚本不点击任何坐标。"
  echo "请在设备上手动切到目标页面，再回终端按回车截图。"
  local i name answer
  for i in "${!SCREENS[@]}"; do
    name=${SCREENS[$i]}
    printf '[%d/%d] 切到「%s」后按回车截图（s 跳过，q 退出）：' \
      "$((i + 1))" "${#SCREENS[@]}" "${SCREEN_TITLES[$i]}"
    if ! read -r answer; then
      echo
      echo "输入结束，停止。"
      return 0
    fi
    echo
    case $answer in
      q | Q)
        echo "已退出。"
        return 0
        ;;
      s | S)
        echo "  跳过 $name"
        continue
        ;;
    esac
    # 用户输入了别的文字 → 当作自定义文件名，方便补拍。
    if [[ -n $answer ]]; then
      name=$answer
    fi
    capture "$name" || true
  done
  echo "完成。截图在 $OUT_DIR/"
}

check_mode() {
  echo "== P4-6 截图脚本自检 =="
  echo "项目根目录：$ROOT"
  echo "输出目录：$OUT_DIR（有设备时自动 mkdir -p）"

  if [[ -z $ADB ]]; then
    echo "  ✗ 未找到 adb"
    echo "    安装 Android SDK Platform-Tools，或把 platform-tools 加入 PATH；"
    echo "    本机可先 source scripts/env.sh（会导出 ANDROID_HOME）。"
    return 1
  fi
  echo "  ✓ adb：$ADB"
  local version
  if version=$("$ADB" version 2>&1 | head -n 1); then
    echo "  ✓ adb 版本：$version"
  else
    echo "  ✗ adb version 执行失败"
    return 1
  fi

  if ! list_serials; then
    printf '  ✗ adb devices 执行失败：\n%s\n' "${ADB_DEVICES_ERR:-（无输出）}"
    return 1
  fi
  local count=${#SERIALS[@]}
  if ((count == 0)); then
    echo "  ○ 未检测到设备"
    echo "    接上 USB 并开启 USB 调试，或启动模拟器后重跑 --check；"
    echo "    无设备时只能做脚本/静态检查，不能截图。"
    echo
    usage_brief
    echo "检查完成：脚本与 adb 可用；当前无设备，未截图。"
    return 0
  fi

  echo "  ✓ 检测到 $count 台设备：${SERIALS[*]}"
  if ((count == 1)); then
    SERIAL=${SERIALS[0]}
  elif [[ -n ${ANDROID_SERIAL:-} ]]; then
    SERIAL=$ANDROID_SERIAL
  fi
  local model
  model=$(adb_cmd shell getprop ro.product.model 2>/dev/null | tr -d '\r')
  if [[ -n $model ]]; then
    echo "  ✓ 设备型号：$model"
  fi
  local resolution
  resolution=$(adb_cmd shell wm size 2>/dev/null | tr -d '\r')
  if [[ -n $resolution ]]; then
    echo "  ✓ 屏幕：$resolution"
  fi
  mkdir -p "$OUT_DIR" && echo "  ✓ 输出目录已就绪：$OUT_DIR"
  echo
  usage_brief
  echo "检查完成：脚本与 adb 可用；设备已就绪，可以截图。"
  return 0
}

# ---------------- 参数解析 ----------------

MODE=""
SHOT_NAME=""

while (($# > 0)); do
  case "$1" in
    -h | --help)
      MODE=help
      shift
      ;;
    --check)
      MODE=check
      shift
      ;;
    --auto)
      MODE=auto
      shift
      ;;
    --out)
      (($# >= 2)) || die "--out 需要目录参数"
      OUT_DIR=$2
      shift 2
      ;;
    --out=*)
      OUT_DIR=${1#--out=}
      shift
      ;;
    --shot)
      (($# >= 2)) || die "--shot 需要文件名（不要带 .png）"
      SHOT_NAME=$2
      MODE=shot
      shift 2
      ;;
    --shot=*)
      SHOT_NAME=${1#--shot=}
      MODE=shot
      shift
      ;;
    *)
      die "未知参数：$1（--help 看用法）"
      ;;
  esac
done

[[ -n $OUT_DIR ]] || die "--out 不能为空"
[[ -n $MODE ]] || MODE=interactive

ADB=$(find_adb) || ADB=""

case $MODE in
  help)
    usage
    exit 0
    ;;
  check)
    check_mode
    exit $?
    ;;
  shot)
    valid_name "$SHOT_NAME" || die "--shot 的文件名不合法：$SHOT_NAME"
    ;;
esac

if [[ -z $ADB ]]; then
  echo "✗ 未找到 adb。"
  echo "  安装 Android SDK Platform-Tools，或把 platform-tools 加入 PATH；"
  echo "  本机可先 source scripts/env.sh（会导出 ANDROID_HOME）。"
  exit 1
fi

if ! resolve_device; then
  exit 1
fi

mkdir -p "$OUT_DIR" || {
  echo "✗ 无法创建输出目录：$OUT_DIR"
  exit 1
}

case $MODE in
  shot)
    capture "$SHOT_NAME"
    exit $?
    ;;
  auto)
    launch_home || exit 1
    capture home
    exit $?
    ;;
  interactive)
    interactive
    exit 0
    ;;
esac
