#!/usr/bin/env bash
# P4-2 文档与代码一致性门禁。
#
# 2026-11-16 的教训：文档里声称「已实现」的东西代码里却没有，文档一旦可以
# 「口头完成」，它就不再是验收依据。这个脚本把**容易说谎的几处**变成硬断言：
# 任一边改了而另一边没跟上，就红。
#
# 面向 2026-11-30 文档体系重构（v1.0 基线）：docs/ 旧编号体系（01–15、
# archive/decisions/journal/screenshots）已整体移除；本脚本只对新文档
# docs/README.md + 01–07 做断言，且保持「可计算数字唯一维护」：
# 能从代码读出来的，文档只抄结论，这里重算比对。
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0
pass=0

ok() { pass=$((pass + 1)); printf '  ✓ %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  ✗ %s\n' "$1"; }

# grep -q 的包装：文件必须存在且包含模式
has() {
  local file=$1 pattern=$2 message=$3
  if [[ ! -f $file ]]; then bad "$message（文件不存在：$file）"; return; fi
  if grep -qE -- "$pattern" "$file"; then ok "$message"; else bad "$message"; fi
}

# 断言两个数值相等：从两个文件各取一个数
same_number() {
  local a_file=$1 a_pat=$2 b_file=$3 b_pat=$4 message=$5
  local a b
  a=$(grep -oE -- "$a_pat" "$a_file" | head -1 | grep -oE '[0-9]+(\.[0-9]+)*' | tail -1)
  b=$(grep -oE -- "$b_pat" "$b_file" | head -1 | grep -oE '[0-9]+(\.[0-9]+)*' | tail -1)
  if [[ -n ${a:-} && ${a:-} == "${b:-}" ]]; then
    ok "$message（$a）"
  else
    bad "$message（$a_file=$a vs $b_file=$b）"
  fi
}

echo "== 0. 文档体系结构 =="
for f in docs/README.md docs/01-架构与工程总览.md docs/02-前端.md docs/03-算法.md \
         docs/04-后端.md docs/05-接口与数据契约.md docs/06-测试与质量.md docs/07-发布与合规.md; do
  [[ -f $f ]] && ok "存在 $f" || bad "缺少 $f"
done
# 新体系不保留任何旧编号文档/历史目录
for gone in docs/01-设计文档.md docs/archive docs/decisions docs/journal docs/screenshots \
            CHANGELOG.md; do
  [[ ! -e $gone ]] && ok "已移除 $gone" || bad "不应存在 $gone"
done
has docs/README.md "v1.0" "README 声明 v1.0 基线"
has docs/README.md "维护规则" "README 有维护规则"
# 文档不得真的“链接到”已删除的旧文档 / 历史体系（纯文字说明如「archive 已删除」不算）
if grep -rnE '\]\(docs/(01-设计文档|02-接口与数据契约|03-算法手册|04-算法手册|05-数据源选型|06-实现与验收|07-发布待办|09-隐私政策|10-第三方|11-API|12-专题|15-功能)|docs/(archive|decisions|journal|screenshots)/)' docs/ 2>/dev/null >/dev/null; then
  bad "有文档链接到了已删除的旧文档/历史体系（archive/decisions/journal/screenshots/旧编号）"
else
  ok "无旧文档体系链接"
fi
# 各文档体量受控（除 README 外 ≤ 400 行）
for f in docs/0[1-7]-*.md; do
  n=$(wc -l < "$f")
  if (( n > 400 )); then
    bad "$f 已 $n 行（上限 400）"
  else
    ok "$f 体量受控（$n 行）"
  fi
done

echo "== 1. 应用身份 =="
has lib/ui/strings.dart "appTitle = '[^']*天气'" "应用名必须含「天气」（否则商店搜不到）"
has android/app/build.gradle.kts 'applicationId = "com\.qinglan\.weather"' "applicationId 已定稿"
has android/app/build.gradle.kts 'namespace = "com\.qinglan\.weather"' "namespace 与 applicationId 一致"
has android/app/build.gradle.kts 'signingConfigs\.getByName\("release"\)' "release 使用正式签名配置"
has android/app/src/main/AndroidManifest.xml 'android:label="晴岚天气"' "桌面应用名"
if grep -rIq --exclude-dir=build --exclude-dir=.gradle "com\.tianqi\.tianqi" android lib 2>/dev/null; then
  bad "仍有模板包名 com.tianqi.tianqi 残留"
else
  ok "无模板包名残留"
fi

echo "== 2. 隐私承诺 ⇔ 实现 =="
has android/app/src/main/AndroidManifest.xml 'android:allowBackup="false"' "manifest 关闭系统云备份"
has lib/ui/strings.dart "privacySummary" "设置页有隐私摘要"
if grep -q "云备份" lib/ui/strings.dart && ! grep -q 'android:allowBackup="false"' android/app/src/main/AndroidManifest.xml; then
  bad "文案承诺「不参与云备份」但 manifest 未关 allowBackup"
else
  ok "「不参与云备份」与 manifest 一致"
fi
# 隐私正文 clause 与 docs/07 披露一致：每个 clause title 都在发布文档里出现
for kw in "我们是谁" "我们收集什么" "位置信息怎么用" "数据存在哪里" "保留多久" "如何删除" "第三方服务" "权限说明" "未成年人" "政策更新与联系我们"; do
  if grep -q "$kw" lib/ui/privacy_policy.dart && grep -q "$kw" docs/07-发布与合规.md; then
    ok "隐私十节均披露（「$kw」）"
  else
    bad "隐私条款「$kw」未同步到 docs/07"
  fi
done
has docs/07-发布与合规.md "和风天气" "发布文档披露唯一第三方数据源"
has docs/07-发布与合规.md "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" "发布文档说明电池优化权限的商店合规要点"
has docs/05-接口与数据契约.md "X-QW-Api-Key" "契约文档写明和风认证头"
has docs/05-接口与数据契约.md "X-Android-Package-Name" "契约文档写明应用限制头"
has docs/05-接口与数据契约.md "X-Android-Cert" "契约文档写明签名头"

echo "== 3. 关键常量 =="
same_number lib/data/api/qweather_api.dart "forecastDays = [0-9]+" lib/ui/u05_budget.dart "kMaxForecastDays = [0-9]+" "预报天数常量两处一致"
has lib/data/api/qweather_api.dart "forecastDays = 7" "预报天数 = 7（套餐上限/产品决策）"
has lib/domain/cache_policy/c01_cache_key.dart "kCacheSchemaVersion = [0-9]+" "缓存 schema 版本常量存在（唯一真相）"
has docs/05-接口与数据契约.md "schemaVersion" "契约文档说明缓存 schema 版本"

echo "== 4. 依赖与权限清单（docs/07） =="
for dep in flutter_riverpod http shared_preferences timezone intl geolocator material_ui sensors_plus share_plus flutter_local_notifications workmanager; do
  has docs/07-发布与合规.md "\`$dep\`" "依赖清单覆盖 $dep"
done
for perm in ACCESS_COARSE_LOCATION ACCESS_FINE_LOCATION POST_NOTIFICATIONS ACCESS_NETWORK_STATE RECEIVE_BOOT_COMPLETED REQUEST_IGNORE_BATTERY_OPTIMIZATIONS; do
  has docs/07-发布与合规.md "$perm" "权限清单覆盖 $perm"
done
has docs/07-发布与合规.md "广告|统计" "依赖清单声明无广告/统计 SDK"
# pubspec 依赖数 ↔ docs/07 声明数：只统计 dependencies: 段（排除 sdk: flutter 行）
actual_deps=$(awk '
  /^dependencies:/ { in_deps=1; next }
  /^dev_dependencies:/ { in_deps=0 }
  in_deps && /^  [a-zA-Z_]+:/ && NF >= 2 && $2 != "sdk:" { n++ }
  END { print n+0 }
' pubspec.yaml)
doc_deps=$(grep -oE "运行时依赖 [0-9]+ 个|运行时依赖（[0-9]+ 个）" docs/07-发布与合规.md | grep -oE "[0-9]+" | head -1)
if [[ -n $doc_deps && "$actual_deps" == "$doc_deps" ]]; then
  ok "依赖数量一致（$actual_deps 个）"
else
  bad "依赖数量不一致：pubspec=$actual_deps，docs/07=$doc_deps（文档写「运行时依赖 N 个」）"
fi

echo "== 5. 算法清单（docs/03） =="
# 03 的算法表应覆盖 lib/domain 实际存在的算法 id（T/W/Q/C/L/U/E/S 前缀 + 编号），
# 只断言「文档覆盖了一组」+「组数正确」，不枚举每个 id（枚举会双重维护）。
for grp in T W Q C L U E S; do
  n=$(grep -rcE "^.{0,20}\b${grp}-[0-9]{2}\b" lib/domain/ 2>/dev/null | awk -F: '{s+=$2} END{print s+0}')
  if grep -q "${grp} 组" docs/03-算法.md || grep -qE "^\| *${grp} *\|" docs/03-算法.md; then
    ok "03 算法文档覆盖 ${grp} 组（代码共 $n 条）"
  else
    bad "03 缺 ${grp} 组算法（代码有 $n 条）"
  fi
done
has docs/03-算法.md "lib/domain/" "03 给出文件映射"

echo "== 6. 工程与构建 =="
has docs/01-架构与工程总览.md "lib/(core|domain)" "01 覆盖分层"
has docs/01-架构与工程总览.md "QWEATHER" "01 覆盖凭据注入"
has docs/04-后端.md "worker.js" "04 覆盖 Cloudflare Worker"
has docs/04-后端.md "node-server" "04 覆盖 Node 自建版"
has docs/04-后端.md "PER_MINUTE_LIMIT" "04 写清限频"
has docs/06-测试与质量.md "flutter test" "06 覆盖测试门禁"
has docs/06-测试与质量.md "coverage" "06 覆盖覆盖率"
has docs/02-前端.md "MethodChannel" "02 覆盖原生通道"

echo "== 7. 版本基线 =="
# pubspec 的 version 是构建号唯一真相；文档统一按 v1.0 描述。
pub_ver=$(grep -E '^version:' pubspec.yaml | sed 's/version: *//' | tr -d '[:space:]')
val=$(grep -oE '^[0-9]+\.[0-9]+\.[0-9]+' <<< "$pub_ver")
if grep -qE "构建号唯一真相是 \`pubspec.yaml\` 的 \`version:\`|构建号以 pubspec 为准|构建号.*以 pubspec" docs/README.md; then
  ok "README 声明构建号唯一真相（pubspec，现 $pub_ver）"
else
  bad "README 未声明构建号唯一真相"
fi
# 文档不得把构建号写死（1.x.y 版本号会漂）
if grep -rnE "1\.[0-9]+\.[0-9]+\+[0-9]+" docs/*.md 2>/dev/null | grep -v README.md >/dev/null; then
  bad "有文档写死了构建号（如 1.8.0+11），只写 v1.0 与「以 pubspec 为准」"
else
  ok "无文档写死构建号"
fi

echo "== 8. 门禁覆盖率提示 =="
# 参考旧脚本的诚实原则：列出没有任何机械校验、只靠人读的文档。
gate_body=$(cat scripts/check_docs.sh)
all_lines=0
checked_lines=0
unchecked_groups=""
while IFS= read -r f; do
  [[ -f $f ]] || continue
  n=$(wc -l < "$f")
  all_lines=$((all_lines + n))
  if echo "$gate_body" | grep -qF "$f"; then
    checked_lines=$((checked_lines + n))
  else
    d=$(dirname "$f")
    if [[ "$d" == "docs" ]]; then
      unchecked_groups="$unchecked_groups $(basename "$f" | sed 's/-.*//')"
    else
      unchecked_groups="$unchecked_groups ${d#docs/}/"
    fi
  fi
done < <(find docs -name '*.md' | sort)
unchecked_lines=$((all_lines - checked_lines))
pct=$((checked_lines * 100 / all_lines))
echo "  门禁引用到的文档合计 ${checked_lines} 行 / 全部 ${all_lines} 行（${pct}%）"
if ((unchecked_lines > 0)); then
  groups=$(echo $unchecked_groups | tr ' ' '\n' | sort -u | tr '\n' ' ')
  echo "  ⚠️  ${unchecked_lines} 行没有任何机械校验：${groups}"
  echo "      这些文档只靠人读。门禁绿不代表它们对。"
fi

echo
echo "通过 $pass 项，失败 $fail 项。"
if ((fail > 0)); then
  echo "文档/代码一致性未通过。"
  exit 1
fi
echo "文档/代码一致性通过。"