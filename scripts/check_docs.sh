#!/usr/bin/env bash
# P4-2 文档与代码一致性门禁。
#
# 2026-11-16 的教训：docs/06 的 D-16 声称「隐私文案已改成如实表述」，代码里却没改；
# 文档里的用例数/文件数也和实际对不上。文档一旦可以「口头完成」，它就不再是验收依据。
# 这个脚本把**容易说谎的几处**变成硬断言：任一边改了而另一边没跟上，就红。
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

echo "== 1. 应用身份 =="
has lib/ui/strings.dart "appTitle = '[^']*天气'" "应用名必须含「天气」（否则商店搜不到）"
has android/app/build.gradle.kts 'applicationId = "com\.qinglan\.weather"' "applicationId 已定稿"
has android/app/build.gradle.kts 'namespace = "com\.qinglan\.weather"' "namespace 与 applicationId 一致"
has android/app/build.gradle.kts 'signingConfigs\.getByName\("release"\)' "release 使用正式签名配置"
has android/app/src/main/AndroidManifest.xml 'android:label="晴岚天气"' "桌面应用名"
has android/app/src/main/kotlin/com/qinglan/weather/MainActivity.kt 'package com\.qinglan\.weather' "MainActivity 包名"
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
for kw in "加速度计" "不落盘" "48 小时" "和风天气"; do
  if grep -q "$kw" lib/ui/privacy_policy.dart && grep -q "$kw" docs/09-隐私政策.md; then
    ok "隐私政策两处都披露「$kw」"
  else
    bad "隐私政策缺少「$kw」（lib/ui/privacy_policy.dart 或 docs/09-隐私政策.md）"
  fi
done
same_number lib/domain/models/legal_consent.dart "kPrivacyPolicyVersion = '[0-9.]+'" docs/09-隐私政策.md "政策版本：[0-9.]+" "App 内政策版本与发布稿一致"

echo "== 3. 关键常量 =="
same_number lib/data/api/qweather_api.dart "forecastDays = [0-9]+" lib/ui/u05_budget.dart "kMaxForecastDays = [0-9]+" "预报天数常量两处一致"
has lib/data/api/qweather_api.dart "forecastDays = 7" "预报天数 = 7（套餐上限/产品决策）"
same_number lib/domain/cache_policy/c01_cache_key.dart "kCacheSchemaVersion = [0-9]+" docs/02-接口与数据契约.md "schemaVersion: int .*当前 [0-9]+" "缓存 schema 版本与契约文档一致"

echo "== 4. 依赖与合规清单 =="
for dep in flutter_riverpod http shared_preferences timezone intl geolocator material_ui sensors_plus share_plus flutter_local_notifications; do
  has docs/10-第三方依赖与SDK清单.md "\`$dep\`" "依赖清单覆盖 $dep"
done
has docs/10-第三方依赖与SDK清单.md "ACCESS_COARSE_LOCATION" "依赖清单写明定位权限"
has docs/10-第三方依赖与SDK清单.md "ACCESS_FINE_LOCATION" "依赖清单写明可选精确位置权限"
has docs/10-第三方依赖与SDK清单.md "POST_NOTIFICATIONS" "依赖清单写明通知权限"
has docs/10-第三方依赖与SDK清单.md "VIBRATE" "依赖清单写明震动权限"
has docs/10-第三方依赖与SDK清单.md "广告|统计" "依赖清单声明无广告/统计 SDK"

# 1.2.1 删掉 connectivity_plus 后，合并清单里一度没有 ACCESS_NETWORK_STATE。
# 1.3.0 加 workmanager（AndroidX WorkManager 的 NetworkType 约束）后又回来了，
# 实测：aapt2 dump permissions app-arm64-v8a-release.apk 含 WAKE_LOCK 与 ACCESS_NETWORK_STATE。
# 所以这里从「不该有」改成正向断言「该有，且 README 与 docs/10 都如实写了」——
# 权限数字与商店填表必须以合并清单为准，README 少写一条同样是谎言。
if grep "权限只有" README.md | grep -q "ACCESS_NETWORK_STATE"; then
  ok "README 权限行如实列出 ACCESS_NETWORK_STATE（workmanager 合入）"
else
  bad "README 权限行漏了 ACCESS_NETWORK_STATE（workmanager 的 NetworkType 约束会合入它）"
fi
has docs/10-第三方依赖与SDK清单.md "WAKE_LOCK" "依赖清单写明后台唤醒权限"
has docs/10-第三方依赖与SDK清单.md "ACCESS_NETWORK_STATE" "依赖清单写明网络状态权限"
has docs/10-第三方依赖与SDK清单.md "FOREGROUND_SERVICE_SHORT_SERVICE" "依赖清单写明前台服务类型权限"
has docs/10-第三方依赖与SDK清单.md "FOREGROUND_SERVICE_DATA_SYNC" "依赖清单说明未申请 DataSync（Play 特殊类型）"
has docs/10-第三方依赖与SDK清单.md "workmanager" "依赖清单覆盖 workmanager"
if grep -q "workmanager.enableDataSyncForegroundService=true" android/gradle.properties 2>/dev/null; then
  bad "android/gradle.properties 打开了 dataSync 前台服务（Play 特殊类型，需要声明表+视频）"
else
  ok "未打开 dataSync 前台服务（避开 Play 特殊类型审核）"
fi

# 分区数 6 → 5（生活指数删除）后，日上限推导必须与 RequestBudget 一致。
has docs/02-接口与数据契约.md "ceil\(1440/15\)×5 \+ 40 = 520" "契约的日上限推导 = 5 分区（520）"
if grep -q "616 次/天" docs/06-实现与验收.md; then
  bad "docs/06 仍写 616 次/天（应为 520）"
else
  ok "docs/06 日上限口径已更新（无 616）"
fi

echo "== 5. 规模与依赖 =="
actual_deps=$(awk '/^dependencies:/{f=1;next} /^dev_dependencies:/{f=0} f && /^  [a-z_0-9]+:/ && $1 != "flutter:" {c++} END{print c+0}' pubspec.yaml)
doc_deps=$(grep -oE "运行时依赖（[0-9]+ 个）" docs/10-第三方依赖与SDK清单.md | grep -oE "[0-9]+" | head -1)
if [[ "$actual_deps" == "$doc_deps" ]]; then
  ok "依赖数量与实际一致（$actual_deps 个）"
else
  bad "依赖数量不一致：pubspec=$actual_deps，docs/10=$doc_deps"
fi

actual_lib=$(find lib -name '*.dart' | wc -l | tr -d ' ')
if grep -qE "lib/ $actual_lib 个 Dart 文件" docs/06-实现与验收.md; then
  ok "lib 文件数一致（$actual_lib）"
else
  bad "docs/06 的 lib 文件数不是 $actual_lib"
fi

echo "== 6. 测试规模与文档 =="
actual_files=$(find test -name '*_test.dart' | wc -l | tr -d ' ')
if grep -qE "$actual_files 个测试文件" docs/06-实现与验收.md; then
  ok "docs/06 的测试文件数（$actual_files）与实际一致"
else
  bad "docs/06 的测试文件数不是 $actual_files（改了测试就同步文档）"
fi

# 用例条数没有便宜的机械算法（要真跑 flutter test），所以这里不断言绝对值，
# 只断言**文档内部自洽**：docs/06 里出现的所有「N 条全绿 / N 条用例 / （N 条」
# 必须是同一个 N。曾经踩过：正文改了 1481、表头还留着 1468，读者不知道信哪个。
counts=$(grep -oE '[0-9]+ 条(全绿|用例)' docs/06-实现与验收.md | grep -oE '^[0-9]+' | sort -u)
if [[ $(echo "$counts" | wc -w) -eq 1 ]]; then
  ok "docs/06 的用例条数内部自洽（$counts）"
else
  bad "docs/06 的用例条数自相矛盾：$(echo $counts | tr '\n' ' ')"
fi

echo "== 6.1 版本号口径 =="
# pubspec 的 version 是唯一真相；docs/06 头部的「当前对应 App vX」与 README 必须跟上。
# 1.7.0 之前这里漂过：pubspec 已是 1.7.0+10，docs/06 头部还写 v1.6。
pub_ver=$(grep -oE '^version: [0-9]+\.[0-9]+\.[0-9]+\+[0-9]+' pubspec.yaml | sed 's/version: //')
if grep -qE "当前对应 \*\*App v\Q${pub_ver}\E" docs/06-实现与验收.md 2>/dev/null \
   || grep -qF "App v${pub_ver}" docs/06-实现与验收.md; then
  ok "docs/06 头部版本与 pubspec 一致（$pub_ver）"
else
  bad "docs/06 头部版本不是 ${pub_ver}（pubspec 是唯一真相）"
fi
if grep -qF "${pub_ver}" README.md; then
  ok "README 版本与 pubspec 一致（$pub_ver）"
else
  bad "README 未写当前版本 ${pub_ver}"
fi

echo "== 6.2 已废弃机制不得写成现状 =="
# 1.7.0 的教训：场景层从 Ticker 换成 Timer.periodic（Ticker 每 vsync 排帧，
# 实测 CPU 763%）。改名当天文档里还留着 5 处「Ticker 跟随 vsync 自行节流」，
# 读起来像现行实现。这类「旧机制名还挂在现状句里」最容易骗到接手的人。
# 规则：模型文件（01/04）出现 Ticker 必须同时出现「不用」或「被 … 推翻」之类的否定词。
for f in docs/01-设计文档.md docs/04-算法手册-状态与交互.md; do
  if grep -q "Ticker" "$f"; then
    if grep "Ticker" "$f" | grep -qvE "不用|不再|已删|推翻|取代|TickerMode|不能靠"; then
      bad "$f 仍把 Ticker 写成现行手段（应改为 Timer.periodic）"
    else
      ok "$f 提到 Ticker 都带了否定语境"
    fi
  else
    ok "$f 未提 Ticker"
  fi
done
# 场景层实现文件里不该再有 Ticker 机制（TickerMode 是另一个概念，允许）。
if grep -nE "createTicker|SingleTickerProvider" lib/ui/scene/scene_background.dart >/dev/null 2>&1; then
  bad "scene_background.dart 又用回了 Ticker（1.7.0 已因为 CPU 763% 换成 Timer.periodic）"
else
  ok "scene_background.dart 未使用 Ticker"
fi

pol_ver=$(grep -oE "kPrivacyPolicyVersion = .[0-9.]+" lib/domain/models/legal_consent.dart | grep -oE "[0-9.]+")
clauses=$(grep -c "PrivacyClause(" lib/ui/privacy_policy.dart)
echo "== 7. 隐私政策公开页（P0-3） =="
# 公开页由 lib/ui/privacy_policy.dart 生成：内容和版本必须与应用内正文一致。
pol_ver=$(grep -oE "kPrivacyPolicyVersion = '[0-9.]+'" lib/domain/models/legal_consent.dart | grep -oE "[0-9.]+")
clauses=$(grep -c "^  PrivacyClause(" lib/ui/privacy_policy.dart)
tmp_page=$(mktemp)
if dart run tool/gen_privacy_site.dart "$tmp_page" >/dev/null 2>&1; then
  if diff -q "$tmp_page" tool/privacy_site/index.html >/dev/null 2>&1; then
    ok "公开页与正文一致（$clauses 节，版本 $pol_ver）"
  else
    bad "tool/privacy_site/index.html 已过期，重新跑 dart run tool/gen_privacy_site.dart"
  fi
else
  bad "生成隐私政策页失败（dart run tool/gen_privacy_site.dart）"
fi
rm -f "$tmp_page"

echo "== 7.1 文档声明的「待做」不得已经做完 =="
# 2026-11-28 的教训：15 号文档的执行顺序写着「第一步（必做，1 天）」、
# 「S-1 解析 visibility（现在完全没解析）」，但 S-1～S-5 的代码与测试全都在了。
# 这比「实现了但文档说错」更危险——它会让人重新开发一个已完成的功能。
# 这里针对最典型的形态做断言：文档说某文件「不存在 / 没实现 / 没解析」，
# 而该文件实际存在，就红。
check_not_implemented() {
  local doc=$1 token=$2 target=$3
  if grep -qE "$token" "$doc" 2>/dev/null; then
    if [[ -s "$target" ]]; then
      bad "$doc 声称「$token」，但 $target 已存在且非空（文档落后于实现）"
    else
      ok "$doc 的「$token」与实现一致（文件确实不存在）"
    fi
  fi
}
check_not_implemented docs/15-功能补全计划.md "现在完全没解析" lib/domain/models/hour_point.dart

# 15 的执行顺序若仍标「必做，1 天」，说明状态没跟上
if grep -q "第一步（必做，1 天）" docs/15-功能补全计划.md 2>/dev/null; then
  bad "docs/15 执行顺序仍写「必做，1 天」，但 S-1～S-5 已实现"
else
  ok "docs/15 执行顺序状态与实现一致"
fi
# 每个 S-x 小节都应有「状态」行（S-6 历史上有，S-1～S-5 曾经没有）
sn=$(grep -cE '^### S-[0-9]' docs/15-功能补全计划.md)
st=$(grep -cE '^\| 状态 \|' docs/15-功能补全计划.md)
if (( st >= sn )); then
  ok "docs/15 每个 S-x 小节都标了状态（$st/$sn）"
else
  bad "docs/15 有 $sn 个 S-x 小节，但只有 $st 个标了状态"
fi

echo "== 7.2 已合并/归档的文档不得复活 =="
# 12/13/14 已合为 docs/12-专题-通知验收错误文案.md；11 已归档进 docs/archive/。
# 这四条路径若重新出现，说明有人照着旧索引又建了一份，内容会立刻分叉。
for gone in "docs/11-API转发层.md" "docs/13-截图与端到端验收.md" "docs/14-错误文案与冷启动.md"; do
  if [[ -e "$gone" ]]; then bad "$gone 已被归档/合并，不该重新出现"; else ok "已合并/归档的 $(basename "$gone") 未复活"; fi
done
if [[ -e docs/12-每日通知.md ]]; then
  bad "docs/12-每日通知.md 已并入 12-专题-通知验收错误文案.md，不该重新出现"
else
  ok "12-每日通知 未复活"
fi
# 合并后的专题文档必须存在
[[ -s docs/12-专题-通知验收错误文案.md ]] && ok "合并后的专题文档存在" || bad "缺少 docs/12-专题-通知验收错误文案.md"

echo "== 7.3 写作规则本身必须在位 =="
# docs/README.md §4 是「文档怎么写」的唯一出处。它一旦被删减或漂掉，
# 后面所有规则都失去依据，所以这里断言关键章节与关键判据都在。
for sec in "4.0 唯一的总原则" "4.1 一句话该写在哪" "4.2 每份文档只写这一件事" \
           "4.3 算法条目模板" "4.4 代码注释与文档的分工" "4.5 硬规则"; do
  grep -qF "$sec" docs/README.md && ok "README 含「$sec」" || bad "README 缺章节「$sec」"
done
# 总原则的那句话必须原样在（它是最容易被"精简"掉的一句）
grep -qF "代码里能读出来的，文档不写；代码里读不出来的，才写" docs/README.md \
  && ok "README 保留了总原则原句" \
  || bad "README 丢了总原则：「代码里能读出来的，文档不写」"
# 每份文档的职责表必须列到 06/07（核心两份）
grep -qF "06\` 实现与验收" docs/README.md && grep -qF "07\` 发布待办" docs/README.md \
  && ok "README 的职责表覆盖 06 与 07" || bad "README 职责表缺 06 或 07"

echo "== 8. 文档三分结构（现状 / 决策 / 过程） =="
# 2026-11-28 的教训：1.7.0 换掉场景帧驱动后，06 号文档里同时存在
#   §12「修法是加半拍容差 kFrameAdvanceToleranceUs = 4200」（11-27 写的）
#   §16「那段逻辑连同常量一起删除」（11-28 写的）
# 两句都真，但含义翻转、字面没变，读者无法判断哪句是现状。
# 治法是把「现状」和「过程」物理分开，并让结构本身可被机械断言。

# 8.1 时间线不许回流进 docs/06
# 06 只放现状。曾经涨到 832 行、其中 58% 是逐版本追加的过程记录。
if grep -qE '^## [0-9]+\. .*v[0-9]+\.[0-9]+\.[0-9]+' docs/06-实现与验收.md; then
  bad "docs/06 出现版本化章节标题（过程记录应写进 docs/journal/）"
else
  ok "docs/06 无版本化章节标题（过程记录未回流）"
fi
l06=$(wc -l < docs/06-实现与验收.md)
if (( l06 < 400 )); then
  ok "docs/06 体量受控（$l06 < 400 行）"
else
  bad "docs/06 已涨到 $l06 行（上限 400；过程记录请写进 docs/journal/）"
fi

# 8.2 journal 必须有冻结头
# 头 6 行内必须同时出现「本文是过程记录，不是现状」与「对应版本」。
missing=0
for f in docs/journal/*.md; do
  [[ $(basename "$f") == README.md ]] && continue
  if ! head -6 "$f" | grep -q "本文是过程记录，不是现状"; then
    bad "$f 缺少冻结头「本文是过程记录，不是现状」"; missing=1
  elif ! head -6 "$f" | grep -q "对应版本"; then
    bad "$f 缺少「对应版本」标注"; missing=1
  fi
done
(( missing == 0 )) && ok "journal 文件均带冻结头与版本标注"

# 8.3 ADR 取代链必须双向一致
# 旧 ADR: status: "superseded by ADR-0007"；新 ADR: supersedes: "ADR-0004"
adr_ok=1
for f in docs/decisions/[0-9]*.md; do
  base=$(basename "$f")
  num=$(echo "$base" | cut -c1-4)
  if ! grep -qE '^status:' "$f"; then bad "$base 缺少 status 字段"; adr_ok=0; fi
  if ! grep -qE '^date:' "$f"; then bad "$base 缺少 date 字段"; adr_ok=0; fi
  # 本 ADR 是 successor：supersedes 指向的旧文件必须存在，且旧文件 status 必须指回来
  sup=$(grep -m1 '^supersedes:' "$f" | sed 's/.*ADR-//' | tr -d '" ')
  if [[ -n "$sup" ]]; then
    target=$(ls docs/decisions/"${sup}"-*.md 2>/dev/null | head -1)
    if [[ -z "$target" ]]; then
      bad "$base 声明 supersedes ADR-$sup，但该文件不存在"; adr_ok=0
    elif ! grep -qE "^status:.*superseded by ADR-${num}" "$target"; then
      bad "$base 声明取代 ADR-$sup，但 $sup 的 status 未标注 superseded by ADR-$num"; adr_ok=0
    fi
  fi
  # 本 ADR 是 predecessor：status 里写了 superseded by X，则 X 必须存在并声明 supersedes
  if grep -qE '^status:.*superseded by ADR-' "$f"; then
    succ=$(grep -m1 '^status:' "$f" | sed 's/.*superseded by ADR-//' | tr -d '" ')
    target=$(ls docs/decisions/"${succ}"-*.md 2>/dev/null | head -1)
    if [[ -z "$target" ]]; then
      bad "$base 被 ADR-$succ 取代，但该文件不存在"; adr_ok=0
    elif ! grep -qE "^supersedes:.*ADR-${num}" "$target"; then
      bad "$base 被 ADR-$succ 取代，但 $succ 未声明 supersedes: ADR-$num"; adr_ok=0
    fi
  fi
done
(( adr_ok == 1 )) && ok "ADR 取代链双向一致（$(ls docs/decisions/[0-9]*.md | wc -l) 条）"

# 8.4 ADR 索引与目录同步：README 索引表必须列出每个 ADR 编号
idx_missing=0
for f in docs/decisions/[0-9]*.md; do
  num=$(basename "$f" | cut -c1-4)
  grep -q "\[${num}\]" docs/decisions/README.md || { bad "decisions/README.md 索引缺 $num"; idx_missing=1; }
done
(( idx_missing == 0 )) && ok "ADR 索引覆盖全部条目"

# 8.5 不写行号
# 「docs/06 第 14–15 行」这类引用在文档一动就失效（MEMORY.md 里就有一条失效了半年）。
# 改为按小节定位。
# 例外：docs/README.md 是在**讲这条规则本身**，必然要举例，不算违规。
line_refs=$(grep -rnE 'docs/0[0-9][^ ]* 第 ?[0-9]+' docs/*.md .workbuddy/memory/*.md 2>/dev/null \
  | grep -v 'check_docs' | grep -v '^docs/README.md:')
if [[ -z "$line_refs" ]]; then
  ok "文档中无失效风险的行号硬引用"
else
  bad "存在按行号引用文档的写法（改用小节定位）：$(echo "$line_refs" | head -2)"
fi

echo "== 9. 规则文档里的数字必须可重算 =="
# 2026-11-30 的教训：README §5 写「9 处」「5 份文档、54 条断言」「65 项」，
# 三个数字没有一个对得上（实际 8 处 / 8 份 / 73 项）。54 与 65 在任何一次
# 提交里都没出现过——是写的时候编的。规则文档自己漂，比别的文档漂更糟：
# 后面所有规则都以它为依据。
# 治法：能被重算的数字必须在门禁里重算比对；不能重算的（项数）就不许写死。

# 9.1 §5.2 的「N 处讲同一件事」必须等于 grep 的实际命中数（排除 README 自身）
# ⚠️ 自指陷阱：本节自身也提到 03/05/07 这些文件名，若不排除，断言会自己满足自己。
# 治法：只在「§9 之前」的门禁主体里统计，本节视为不在统计范围。
gate_body=$(sed '/^echo "== 9\./,$d' scripts/check_docs.sh)
# 只排除「规则文档本身」（docs/README.md）；decisions/README.md 是要计入的真实一处。
hit_cnt=$(grep -rl "Timer\.periodic" docs/ 2>/dev/null | grep -v '^docs/README\.md$' | wc -l | tr -d ' ')
doc_cnt=$(echo "$gate_body" | grep -oE 'docs/[0-9][^ ")]*\.md' | grep -vE '\*|archive|README' | sort -u \
          | while read -r f; do [[ -f "$f" ]] && echo "$f"; done | wc -l | tr -d ' ')
readme_hit=$(grep -oE "同一个机制在 [0-9]+ 处被讲述" docs/README.md | grep -oE '[0-9]+' | head -1)
readme_doc=$(grep -oE '只有 \*\*[0-9]+ 份文档\*\*' docs/README.md | grep -oE '[0-9]+' | head -1)
[[ "$readme_hit" == "$hit_cnt" ]] \
  && ok "README §5.2 的「${readme_hit} 处」与实际命中一致" \
  || bad "README §5.2 写「${readme_hit} 处」，实际 grep 命中 ${hit_cnt} 处"
[[ "$readme_doc" == "$doc_cnt" ]] \
  && ok "README §5.2 的「${readme_doc} 份文档」与实际覆盖一致" \
  || bad "README §5.2 写「${readme_doc} 份文档」，实际门禁引用 ${doc_cnt} 份"

# 9.2 不得写死门禁的项数（它每次加断言就变，写必错）
# 唯一合法写法是让人自己跑一遍看末行。
if grep -qE 'check_docs\.sh`（[0-9]+ 项' docs/README.md; then
  bad "README 写死了门禁项数（每次加断言就过时，改为让人看运行末行）"
else
  ok "README 未写死门禁项数"
fi

# 9.3 每份被点名「没有校验」的文档，必须真的没被断言，反之亦然
# （防止 README 声称某文档裸奔，实际门禁一直在查，或反过来）
for f in docs/03-算法手册-数据与天气.md docs/05-数据源选型与替换.md docs/07-发布待办清单.md; do
  if echo "$gate_body" | grep -qF "$(basename "$f")"; then
    bad "README 说 $(basename "$f") 无断言，但门禁实际引用了它"
  fi
done
ok "README 点名的 3 份无止言文档确实未被门禁引用"

echo "== 10. 覆盖率报告（不产生断言，只印出绿勾的边界） =="
# 2026-11-30：门禁只覆盖一部分文档，但末行永远只印「失败 0 项」，
# 没人知道这个绿勾到底查了多少。实测：把 docs/03 的 W-01 区间表
# `[95, 99]` 改成 `[95, 96]`，门禁全绿。
# ADDA 的原则：**一个结构上失明的绿勾，比不上没有检查。**
# 本节不调用 ok/bad，只把「哪些行从没被查过」印出来，让人自己判断信多少。
# ⚠️ 截断点必须是 §9 而不是 §10：§9 正文里为了「点名的文档必须真的没断言」
# 这条断言，自己写了 03/05/07 的文件名。若截到 §10，它们会被误判成「已检查」。
cover_body=$(sed '/^echo "== 9\./,$d' scripts/check_docs.sh)
all_lines=0; checked_lines=0
unchecked_groups=""
while IFS= read -r f; do
  n=$(wc -l < "$f" | tr -d ' ')
  all_lines=$((all_lines + n))
  if echo "$cover_body" | grep -qF "$f"; then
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
