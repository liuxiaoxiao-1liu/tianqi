#!/usr/bin/env bash
# 文档/代码一致性门禁（P4-2）。
#
# 设计目标：让「文档漂移」和「规则漂移」变成机械可发现。
#   - 文档漂移 = 文档说的和代码不一样（含代码注释指向已删文档）；
#   - 规则漂移 = 维护规则写了但门禁没实现，或门禁实现了但规则没写。
#
# 规则编号与 docs/README.md 的「机械规则」表一一对应（R1–R14），
# 本脚本在结尾做集合对账：写了没实现、实现了没写，都直接红。
# 每个规则都是一个纯函数（只打印违规行），因此可以被 --self-test 用
# 合成夹具单独验证——门禁自己退化时，自测会先红。
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SELF_DIR/.." && pwd)"
ROOT="$REPO_ROOT"
MODE=gate

while (( $# )); do
  case "$1" in
    --root)    shift; ROOT="${1:?--root 需要一个目录}"; shift ;;
    --self-test) MODE=self_test; shift ;;
    *)         shift ;;
  esac
done
cd "$ROOT" || { echo "无法进入 $ROOT"; exit 2; }

PASSES=0
FAILS=0
CURRENT_RULE=""

ok()  { PASSES=$((PASSES + 1)); printf '  ✓ [%s] %s\n' "$CURRENT_RULE" "$1"; }
bad() { FAILS=$((FAILS + 1));  printf '  ✗ [%s] %s\n' "$CURRENT_RULE" "$1"; }

# run_rule ID 名称 检测函数：函数只输出违规行，空输出 = 通过
run_rule() {
  local id="$1" name="$2"; shift 2
  CURRENT_RULE="$id"
  local out
  out=$("$@" 2>/dev/null)
  if [[ -z ${out:-} ]]; then
    ok "$name"
  else
    while IFS= read -r line; do
      [[ -n $line ]] && bad "$name — $line"
    done <<< "$out"
  fi
}

# ---------------------------------------------------------------- 规则常量
DOC_FILES=(
  docs/README.md
  docs/01-架构与工程总览.md
  docs/02-前端.md
  docs/03-算法.md
  docs/04-后端.md
  docs/05-接口与数据契约.md
  docs/06-测试与质量.md
  docs/07-发布与合规.md
)
DOC_MAX_LINES=400
README_MAX_LINES=80

# 这些路径里的任何一处提到已删文档，都算漂移
SCAN_PATHS=(lib android test integration_test tool scripts docs README.md .workbuddy/memory/MEMORY.md)

# 旧体系（已整体删除）：文件名、目录、CHANGELOG、ADR、旧「NN §」章节引用、行号硬引用
STALE_RE='docs/(01-设计文档|02-接口与数据契约|03-算法手册|04-算法手册|05-数据源选型|06-实现与验收|07-发布待办|09-隐私政策|10-第三方|11-API|12-专题|15-功能)|docs/(archive|decisions|journal|screenshots)|CHANGELOG\.md|ADR-[0-9]{4}|设计文档|契约 §|(0[0-9]|1[0-5]) §|docs/[^ ]*[^0-9] 第 ?[0-9]+ 行'

DEP_LIST=(flutter_riverpod http shared_preferences shared_preferences_android timezone intl geolocator material_ui sensors_plus share_plus flutter_local_notifications workmanager)
PERM_LIST=(ACCESS_COARSE_LOCATION ACCESS_FINE_LOCATION POST_NOTIFICATIONS ACCESS_NETWORK_STATE RECEIVE_BOOT_COMPLETED REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
PRIVACY_CLAUSES=(我们是谁 我们收集什么 位置信息怎么用 数据存在哪里 保留多久 如何删除 第三方服务 权限说明 未成年人 政策更新与联系我们)

# 已实现的规则集合（必须与 docs/README.md 的机械规则表完全一致）
IMPLEMENTED_RULES=(R1 R2 R3 R4 R5 R6 R7 R8 R9 R10 R11 R12 R13 R14 R15)

# ---------------------------------------------------------------- 检测函数
# 每个函数只往 stdout 打印违规行；无输出 = 通过。

_r1_files() {
  local f
  for f in "${DOC_FILES[@]}"; do
    [[ -f $f ]] || echo "缺少 $f"
  done
}

_r2_old_system() {
  local p
  for p in docs/01-设计文档.md docs/02-接口与数据契约.md docs/03-算法手册-数据与天气.md \
           docs/04-算法手册-状态与交互.md docs/05-数据源选型与替换.md docs/06-实现与验收.md \
           docs/07-发布待办清单.md docs/09-隐私政策.md docs/10-第三方依赖与SDK清单.md \
           docs/12-专题-通知验收错误文案.md docs/15-功能补全计划.md \
           docs/archive docs/decisions docs/journal docs/screenshots CHANGELOG.md; do
    [[ ! -e $p ]] || echo "旧体系文件仍在：$p"
  done
}

_r3_stale_refs() {
  local out
  out=$(grep -rnE \
        --exclude=check_docs.sh --exclude-dir=docs_fixtures \
        --exclude-dir=build --exclude-dir=.dart_tool --exclude-dir=node_modules \
        -e "$STALE_RE" "${SCAN_PATHS[@]}" 2>/dev/null)
  # 代码/测试/脚本里不得出现任何 § 章节号（文档内部的自引允许）
  local code_hits
  code_hits=$(grep -rnE '§[0-9]' lib android test integration_test tool scripts 2>/dev/null \
    --exclude=check_docs.sh --exclude-dir=docs_fixtures --exclude-dir=node_modules --exclude-dir=build)
  # docs/README.md 是规则本身，必然要举例提到旧体系
  { printf '%s\n' "${out:-}"; printf '%s\n' "${code_hits:-}"; } \
    | grep -v '^docs/README.md:' | grep -v '^$' || true
}

_r4_size() {
  local f n
  for f in docs/0[1-7]-*.md; do
    [[ -f $f ]] || continue
    n=$(wc -l < "$f")
    (( n > DOC_MAX_LINES )) && echo "$f 已有 $n 行（上限 $DOC_MAX_LINES）"
  done
  if [[ -f docs/README.md ]]; then
    n=$(wc -l < docs/README.md)
    (( n > README_MAX_LINES )) && echo "docs/README.md 已有 $n 行（上限 $README_MAX_LINES）"
  fi
}

_r5_rule_ledger() {
  local declared implemented
  declared=$(grep -oE '^\| *R[0-9]+' docs/README.md 2>/dev/null | grep -oE 'R[0-9]+' | sort -u)
  implemented=$(printf '%s\n' "${IMPLEMENTED_RULES[@]}" | sort -u)
  local r
  for r in $implemented; do
    grep -qx "$r" <<< "$declared" || echo "门禁实现了 $r，但 docs/README.md 未声明"
  done
  for r in $declared; do
    grep -qx "$r" <<< "$implemented" || echo "docs/README.md 声明了 $r，但门禁未实现"
  done
}

_r6_links() {
  local f target base
  for f in docs/*.md; do
    [[ -f $f ]] || continue
    while IFS= read -r target; do
      [[ -z $target ]] && continue
      case "$target" in http*|'#'*|mailto:*) continue ;; esac
      target="${target%%#*}"
      [[ -z $target ]] && continue
      base="docs/$target"
      [[ -e $base ]] || echo "$f 的链接失效：$target"
    done < <(grep -oE '\]\([^)]+\)' "$f" | sed -E 's/^\]\(//; s/\)$//')
  done
}

_r7_algo() {
  local id
  # 双向：代码里的两位编号 ⊆ docs/03，docs/03 表里的编号 ⊆ 代码
  local code_ids doc_ids
  code_ids=$(grep -rhoE '\b(T|W|Q|C|L|S|U|E)-[0-9]{2}\b' lib 2>/dev/null | sort -u)
  for id in $code_ids; do
    grep -qF -- "$id" docs/03-算法.md 2>/dev/null || echo "代码有 $id，docs/03 未收录"
  done
  doc_ids=$(grep -oE '^\| *[TWCQLSE]-[0-9]{2} *\|' docs/03-算法.md 2>/dev/null | grep -oE '[TWCQLSE]-[0-9]{2}' | sort -u)
  for id in $doc_ids; do
    grep -rqF -- "$id" lib 2>/dev/null || echo "docs/03 收录 $id，代码中不存在"
  done
  # 单数字只允许 S 组（通知/突变历史序列），且必须在 docs/03 有双轨说明
  local single
  single=$(grep -rhoE '\bS-[1-9]\b' lib 2>/dev/null | sort -u)
  for id in $single; do
    grep -qF -- "$id" docs/03-算法.md 2>/dev/null || echo "代码有 $id（单数字 S 编号），docs/03 未说明"
  done
  grep -rhoE '\b[TWCQLE]-[1-9]\b' lib 2>/dev/null | sort -u | while IFS= read -r id; do
    echo "非 S 组出现单数字编号 $id（应统一为两位）"
  done
}

_r8_contract() {
  local ep ch short k
  # 端点：代码字面量 ⊆ docs/05
  local code_eps
  code_eps=$(grep -ohE "'/[a-z0-9/{}._-]+'" lib/data/api/qweather_api.dart 2>/dev/null | tr -d "'" \
             | grep -E '^/(weather|airquality|weatheralert|v7|geo)' | sort -u)
  for ep in $code_eps; do
    grep -qF -- "$ep" docs/05-接口与数据契约.md 2>/dev/null || echo "端点 $ep 未写入 docs/05"
  done
  # 反向：docs/05 表中的路径必须能在代码或转发层白名单里找到
  local doc_eps
  doc_eps=$(grep -oE '\| *`/[a-z0-9/{}._-]+`' docs/05-接口与数据契约.md 2>/dev/null \
            | grep -oE '/[a-z0-9/{}._-]+' | sed -E 's#/\{[a-z]+\}##g' | sed -E 's#/+$##' | sort -u)
  for ep in $doc_eps; do
    grep -qF -- "$ep" lib/data/api/qweather_api.dart 2>/dev/null \
      || grep -qF -- "$ep" tool/proxy/worker.js 2>/dev/null \
      || echo "docs/05 端点 $ep 在代码与转发层白名单里都不存在"
  done
  # MethodChannel：Kotlin ⊆ docs/05，docs/05 ⊆ Kotlin
  local kotlin_ch
  kotlin_ch=$(grep -rhoE '"com\.qinglan\.weather/[a-z_]+"' android/app/src/main/kotlin/com/qinglan/weather/*.kt 2>/dev/null | tr -d '"' | sort -u)
  for ch in $kotlin_ch; do
    grep -qF -- "$ch" docs/05-接口与数据契约.md 2>/dev/null || echo "通道 $ch 未写入 docs/05"
  done
  local doc_ch
  doc_ch=$(grep -oE 'com\.qinglan\.weather/[a-z_]+' docs/05-接口与数据契约.md 2>/dev/null | sort -u)
  for ch in $doc_ch; do
    grep -rqF -- "$ch" android/app/src/main/kotlin 2>/dev/null || echo "docs/05 通道 $ch 在 Kotlin 中不存在"
  done
  # 屏幕：lib/ui/screens/*.dart ⊆ docs/02
  local f
  for f in lib/ui/screens/*.dart; do
    [[ -f $f ]] || continue
    grep -qF -- "$(basename "$f")" docs/02-前端.md 2>/dev/null || echo "屏幕 $(basename "$f") 未写入 docs/02"
  done
  # prefs 键：docs/05  表里的键在代码中可检索
  local keys
  keys=$(sed -n '/## 7 本地存储键/,/## 8/p' docs/05-接口与数据契约.md 2>/dev/null \
         | grep -oE '^\| *`[a-zA-Z0-9:_-]+`' | sed -E 's/^\| *`//; s/`$//' | sort -u)
  for k in $keys; do
    grep -rqF -- "'$k'" lib android 2>/dev/null || echo "prefs 键 $k 未在代码中找到"
  done
}

_r9_facts() {
  local dep perm kw n
  # 权限：manifest ⊆ docs/07
  local perm_list
  perm_list=$(grep -oE 'android:name="android\.permission\.[A-Z_]+"' android/app/src/main/AndroidManifest.xml 2>/dev/null \
              | sed 's/.*permission\.//; s/"//' | sort -u)
  for perm in $perm_list; do
    grep -qF -- "$perm" docs/07-发布与合规.md 2>/dev/null || echo "权限 $perm 未写入 docs/07"
  done
  # 闭包：文档列的权限必须真在 manifest（防止文档编造权限）
  for perm in "${PERM_LIST[@]}"; do
    grep -qF -- "$perm" android/app/src/main/AndroidManifest.xml 2>/dev/null || echo "docs/07 列了 $perm，但 manifest 没有"
  done
  # 依赖：pubspec ⊆ docs/07 + 数量一致
  for dep in "${DEP_LIST[@]}"; do
    grep -qF -- "$dep" pubspec.yaml 2>/dev/null || echo "依赖 $dep 不在 pubspec.yaml"
    grep -qF -- "\`$dep\`" docs/07-发布与合规.md 2>/dev/null || echo "依赖 $dep 未写入 docs/07"
  done
  local actual
  actual=$(awk '
    /^dependencies:/ { in_deps=1; next }
    /^dev_dependencies:/ { in_deps=0 }
    in_deps && /^  [a-zA-Z_]+:/ && NF >= 2 && $2 != "sdk:" { n++ }
    END { print n+0 }
  ' pubspec.yaml)
  local doc_n
  doc_n=$(grep -oE "运行时依赖 [0-9]+ 个|运行时依赖（[0-9]+ 个）" docs/07-发布与合规.md 2>/dev/null | grep -oE '[0-9]+' | head -1)
  [[ -n ${doc_n:-} && "$actual" == "$doc_n" ]] || echo "依赖数量不一致：pubspec=$actual，docs/07=${doc_n:-缺失}"
  # 隐私十节 + 云备份承诺
  for kw in "${PRIVACY_CLAUSES[@]}"; do
    grep -qF -- "$kw" lib/ui/privacy_policy.dart 2>/dev/null || echo "隐私正文缺「$kw」"
    grep -qF -- "$kw" docs/07-发布与合规.md 2>/dev/null || echo "隐私条款「$kw」未同步到 docs/07"
  done
  grep -q 'android:allowBackup="false"' android/app/src/main/AndroidManifest.xml 2>/dev/null \
    || echo "manifest 未关闭 allowBackup"
  # 关键常量
  local fd md
  fd=$(grep -oE 'forecastDays = [0-9]+' lib/data/api/qweather_api.dart 2>/dev/null | grep -oE '[0-9]+' | head -1)
  md=$(grep -oE 'kMaxForecastDays = [0-9]+' lib/ui/u05_budget.dart 2>/dev/null | grep -oE '[0-9]+' | head -1)
  [[ -n ${fd:-} && "$fd" == "${md:-}" ]] || echo "预报天数不一致：qweather_api=$fd，u05_budget=$md"
  grep -qE 'kCacheSchemaVersion = [0-9]+' lib/domain/cache_policy/c01_cache_key.dart 2>/dev/null \
    || echo "缓存 schema 版本常量缺失"
  grep -qF 'schemaVersion' docs/05-接口与数据契约.md 2>/dev/null || echo "docs/05 未说明缓存 schema 版本"
}

_r10_version() {
  local hits
  hits=$(grep -rnE '[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+' docs/*.md 2>/dev/null | grep -v '^docs/README.md:' || true)
  [[ -z $hits ]] || echo "文档写死了构建号（只写 v1.0，构建号以 pubspec 为准）：$hits"
  grep -qE '构建号唯一真相是 `pubspec\.yaml` 的 `version:`' docs/README.md 2>/dev/null \
    || echo "docs/README.md 未声明构建号唯一真相"
}

_r11_history() {
  local hits
  # 文档不得出现 v1.1+ 的版本沿革（历史已整体移除）
  hits=$(grep -rnE 'v1\.[1-9]\b|v0\.[0-9]' docs/*.md 2>/dev/null | grep -v '^docs/README.md:' || true)
  [[ -z $hits ]] || echo "文档出现历史版本号（应只写 v1.0）：$hits"
  # 不得按行号引用
  local line_refs
  line_refs=$(grep -rnE '第 ?[0-9]+(-[0-9]+)? ?行' docs/*.md 2>/dev/null | grep -v '^docs/README.md:' || true)
  [[ -z $line_refs ]] || echo "文档按行号引用（文档一动就失效）：$line_refs"
}

_r12_deprecated() {
  local f
  for f in docs/01-架构与工程总览.md docs/02-前端.md docs/03-算法.md; do
    [[ -f $f ]] || continue
    if grep -q 'Ticker' "$f"; then
      grep 'Ticker' "$f" | grep -qvE '不用|不再|已删|推翻|取代|TickerMode|不能靠|换成' \
        && echo "$f 仍把 Ticker 写成现行手段（应为 Timer.periodic）"
    fi
  done
  if grep -qE 'createTicker|SingleTickerProvider' lib/ui/scene/scene_background.dart 2>/dev/null; then
    echo "scene_background.dart 又用回了 Ticker（1.7.0 已因 CPU 763% 换成 Timer.periodic）"
  fi
}

_r13_privacy_site() {
  local dart_bin tmp
  # 优先用 Flutter 缓存里的 dart SDK（PATH 上的 dart 包装器在只读缓存下会失败）
  dart_bin="${DART_BIN:-}"
  if [[ -z ${dart_bin:-} ]]; then
    local c
    for c in "$HOME/.local/share/flutter/bin/cache/dart-sdk/bin/dart" "$(command -v dart 2>/dev/null || true)"; do
      if [[ -n ${c:-} && -x $c ]]; then dart_bin=$c; break; fi
    done
  fi
  [[ -n ${dart_bin:-} ]] || return 0   # 无 dart 环境时跳过（不误报）
  tmp=$(mktemp)
  if ! "$dart_bin" run tool/gen_privacy_site.dart "$tmp" >/dev/null 2>&1; then
    echo "隐私政策公开页生成失败（dart run tool/gen_privacy_site.dart）"
    rm -f "$tmp"; return 0
  fi
  diff -q "$tmp" tool/privacy_site/index.html >/dev/null 2>&1 \
    || echo "tool/privacy_site/index.html 已过期：重跑 dart run tool/gen_privacy_site.dart"
  rm -f "$tmp"
}

_r14_numbers() {
  # README 与 docs/03 的算法条数必须一致（数字单点维护的跨文档对账）
  local a b
  a=$(grep -oE '[0-9]+ 条算法' README.md 2>/dev/null | grep -oE '[0-9]+' | head -1)
  b=$(grep -oE '合计登记 \*\*[0-9]+ 条' docs/03-算法.md 2>/dev/null | grep -oE '[0-9]+' | head -1)
  if [[ -n ${a:-} && -n ${b:-} && "$a" != "$b" ]]; then
    echo "算法条数不一致：README=$a，docs/03=$b"
  fi
}

_r15_secrets() {
  # 保密文件清单：任何一项都必须被 .gitignore 覆盖，且不得被 git 跟踪
  local p tracked
  for p in 'tool/qweather.env' 'android/key.properties' 'key.properties' '*.jks' '*.keystore' 'tool/proxy/node_modules/'; do
    grep -qF -- "$p" .gitignore 2>/dev/null || echo ".gitignore 未覆盖保密路径：$p"
  done
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    tracked=$(git ls-files 2>/dev/null | grep -E 'qweather\.env$|key\.properties$|(^|/)[^/]+\.(jks|keystore)$' || true)
    [[ -z $tracked ]] || echo "保密文件被 git 跟踪：$tracked"
  fi
}

# ---------------------------------------------------------------- 自测
self_test() {
  local t failed=0 out
  t=$(mktemp -d) || { echo "无法创建临时目录"; return 1; }
  current() { printf '  · %s\n' "$1"; }
  expect_hit() {
    local name="$1" fixture="$2" fn="$3" needle="$4"
    out=$(cd "$fixture" && "$fn" 2>/dev/null)
    if [[ $out == *"$needle"* ]]; then
      printf '  ✓ 自测 %s：按预期检出\n' "$name"
    else
      printf '  ✗ 自测 %s：未检出（期望包含「%s」，实际「%s」）\n' "$name" "$needle" "$out"
      failed=$((failed + 1))
    fi
  }
  expect_clean() {
    local name="$1" fixture="$2" fn="$3"
    out=$(cd "$fixture" && "$fn" 2>/dev/null)
    if [[ -z $out ]]; then
      printf '  ✓ 自测 %s：干净样例通过\n' "$name"
    else
      printf '  ✗ 自测 %s：干净样例被误报「%s」\n' "$name" "$out"
      failed=$((failed + 1))
    fi
  }

  # R3 陈旧引用
  mkdir -p "$t/r3/lib"; printf '/// 见 docs/10-第三方依赖与SDK清单.md\n' > "$t/r3/lib/x.dart"
  expect_hit "R3 陈旧引用" "$t/r3" _r3_stale_refs "docs/10-第三方依赖与SDK清单.md"
  # R2 旧体系复活
  mkdir -p "$t/r2/docs"; : > "$t/r2/CHANGELOG.md"
  expect_hit "R2 旧体系复活" "$t/r2" _r2_old_system "CHANGELOG.md"
  # R1 缺文档
  mkdir -p "$t/r1/docs"
  expect_hit "R1 缺文档" "$t/r1" _r1_files "docs/03-算法.md"
  # R4 体量
  mkdir -p "$t/r4/docs"; for _ in $(seq 1 401); do echo x; done > "$t/r4/docs/05-接口与数据契约.md"
  expect_hit "R4 体量超限" "$t/r4" _r4_size "上限 400"
  # R5 规则对账
  mkdir -p "$t/r5/docs"; printf '| R99 | 不存在的规则 |\n' > "$t/r5/docs/README.md"
  expect_hit "R5 规则漂移" "$t/r5" _r5_rule_ledger "R99"
  # R6 死链
  mkdir -p "$t/r6/docs"; printf '[坏链](./nope.md)\n' > "$t/r6/docs/01-架构与工程总览.md"
  expect_hit "R6 失效链接" "$t/r6" _r6_links "nope.md"
  # R7 算法覆盖
  mkdir -p "$t/r7/lib" "$t/r7/docs"
  printf '/// W-99\n' > "$t/r7/lib/y.dart"; printf '# 03\n' > "$t/r7/docs/03-算法.md"
  expect_hit "R7 算法未入档" "$t/r7" _r7_algo "W-99"
  # R7 干净
  mkdir -p "$t/r7ok/lib" "$t/r7ok/docs"
  printf '/// W-01\n' > "$t/r7ok/lib/z.dart"; printf '| W-01 | x |\n' > "$t/r7ok/docs/03-算法.md"
  expect_clean "R7 双向一致" "$t/r7ok" _r7_algo
  # R15 保密文件未忽略
  mkdir -p "$t/r15"; : > "$t/r15/.gitignore"
  expect_hit "R15 保密文件未忽略" "$t/r15" _r15_secrets "qweather.env"
  # R15 干净
  mkdir -p "$t/r15ok"
  printf 'tool/qweather.env\nandroid/key.properties\nkey.properties\n*.jks\n*.keystore\ntool/proxy/node_modules/\n' > "$t/r15ok/.gitignore"
  expect_clean "R15 保密清单完整" "$t/r15ok" _r15_secrets

  # R10 构建号
  mkdir -p "$t/r10/docs"; printf '版本 1.8.0+11\n' > "$t/r10/docs/02-前端.md"
  expect_hit "R10 写死构建号" "$t/r10" _r10_version "1.8.0+11"

  rm -rf "$t"
  echo
  if (( failed > 0 )); then
    echo "门禁自测未通过（$failed 项）。"
    return 1
  fi
  echo "门禁自测通过。"
  return 0
}

if [[ $MODE == self_test ]]; then
  echo "== 门禁自测（每个检测函数必须能检出预期违规）=="
  self_test || exit 1
  exit 0
fi

# ---------------------------------------------------------------- 主流程
echo "== R1 文档清单 =="
run_rule R1 "8 份文档齐全" _r1_files

echo "== R2 旧体系不得复活 =="
run_rule R2 "旧编号文档/历史目录/CHANGELOG 不存在" _r2_old_system

echo "== R3 全仓引用一致性 =="
run_rule R3 "无陈旧文档引用（代码/测试/脚本/文档/记忆）" _r3_stale_refs

echo "== R4 体量上限 =="
run_rule R4 "文档体量受控（正文 ≤${DOC_MAX_LINES} 行，README ≤${README_MAX_LINES} 行）" _r4_size

echo "== R5 规则对账 =="
run_rule R5 "README 机械规则与门禁实现一一对应" _r5_rule_ledger

echo "== R6 链接完整性 =="
run_rule R6 "文档内相对链接全部可解析" _r6_links

echo "== R7 算法编号双向覆盖 =="
run_rule R7 "代码编号 ⊆ docs/03 且 docs/03 ⊆ 代码" _r7_algo

echo "== R8 接口契约双向覆盖 =="
run_rule R8 "端点/通道/屏幕/prefs 键双向一致" _r8_contract

echo "== R9 业务事实一致 =="
run_rule R9 "权限/依赖/隐私/常量与文档一致" _r9_facts

echo "== R10 版本口径 =="
run_rule R10 "文档不写死构建号，README 声明唯一真相" _r10_version

echo "== R11 不写历史/不写行号 =="
run_rule R11 "文档只描述现状，不按行号引用" _r11_history

echo "== R12 废弃机制不得写成现状 =="
run_rule R12 "Ticker 纪律与场景层实现一致" _r12_deprecated

echo "== R13 隐私公开页同步 =="
run_rule R13 "tool/privacy_site/index.html 与 App 内正文一致" _r13_privacy_site

echo "== R14 跨文档数字对账 =="
run_rule R14 "README 与 docs/03 的算法条数一致" _r14_numbers

echo "== R15 保密文件不入库 =="
run_rule R15 "保密文件均被 .gitignore 覆盖且未被跟踪" _r15_secrets


echo
echo "通过 $PASSES 项，失败 $FAILS 项。"
if (( FAILS > 0 )); then
  echo "文档/代码一致性未通过。"
  exit 1
fi
echo "文档/代码一致性通过。"
