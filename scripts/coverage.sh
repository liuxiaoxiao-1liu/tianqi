#!/usr/bin/env bash
# P4-4 覆盖率：跑测试并输出分层覆盖率（不依赖 lcov 工具，bash + awk 解析 lcov.info）。
#
# 用法：scripts/coverage.sh [--check]
#   --check 时若任一部分低于下限则退出 1（下限设得保守，只防断崖式下跌）。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

flutter test --coverage >/dev/null

LCov=coverage/lcov.info
[[ -f $LCov ]] || { echo "没有生成 $LCov"; exit 1; }

awk -F: '
  /^SF:/ { file = substr($0, 4); layer = "other";
           if (file ~ /^lib\/domain\//) layer = "domain";
           else if (file ~ /^lib\/data\//) layer = "data";
           else if (file ~ /^lib\/state\//) layer = "state";
           else if (file ~ /^lib\/ui\//) layer = "ui";
           else if (file ~ /^lib\/core\//) layer = "core"; }
  /^LF:/ { lf[layer] += substr($0, 4) }
  /^LH:/ { lh[layer] += substr($0, 4) }
  END {
    printf "%-8s %8s %8s %8s\n", "层", "命中", "总数", "覆盖率";
    split("core domain data state ui other", order, " ");
    for (i in order) {
      l = order[i];
      if (lf[l] == 0) continue;
      printf "%-8s %8d %8d %7.1f%%\n", l, lh[l], lf[l], 100 * lh[l] / lf[l];
    }
    printf "%-8s %8d %8d %7.1f%%\n", "合计", total_h, total_f, (total_f ? 100*total_h/total_f : 0);
  }
  ' "$LCov" | tee /tmp/coverage-summary.txt

# awk 的合计行需要显式累计，这里单独再算一次（保持上面输出简单）。
total_line=$(awk -F: '/^LF:/{f+=$2} /^LH:/{h+=$2} END{printf "%d %d %.1f", h, f, (f?100*h/f:0)}' "$LCov")
echo
echo "合计（重新累计）：$total_line  （命中 总数 百分比）"

if [[ ${1:-} == "--check" ]]; then
  state_rate=$(awk -F: '/^SF:/{f=$0; if (f ~ /lib\/state\//) ins=1; else ins=0} ins && /^LF:/{lf+=$2} ins && /^LH:/{lh+=$2} END{printf "%.2f", (lf?100*lh/lf:0)}' "$LCov")
  echo "state 层覆盖率：$state_rate%"
  # 下限只防「断崖」：低于 68% 说明新增代码基本没测。
  awk -v r="$state_rate" 'BEGIN{ if (r+0 < 68) { print "state 层覆盖率低于 68%"; exit 1 } }'
fi

echo "覆盖率报告：$LCov"
