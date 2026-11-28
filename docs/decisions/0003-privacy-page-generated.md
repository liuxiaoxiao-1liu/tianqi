---
status: "accepted"
date: "2026-11-21"
---

# 隐私政策公开页由应用内正文生成，不手写第二份

## 背景与问题

上架需要一份可公开访问的隐私政策页（P0-3）。应用内已有一份正文
（`lib/ui/privacy_policy.dart`，用 `PrivacyClause` 列表声明）。自然地会产生第二份：
手写的 HTML 放到 `tool/privacy_site/index.html`。

问题：两份正文只要有一句不一致，就是合规风险。而人工同步必然漂移——
这和本仓库其他地方的教训完全同型（见 `docs/06 §3` 的数字漂移、`docs/README.md`
的现状句/历史句问题）。

## 决策驱动

- **合规风险**：商店审核会比对应用内正文与公开页
- **不能靠纪律**：靠「记得同步」的机制一定会失效
- **公开页要能静态托管**：不能要求运行一个服务

## 备选方案

- **A. 手写 HTML，改动时人工同步两份**
- **B. 公开页由应用内正文用脚本生成，门禁断言两边逐字节一致**
- **C. 公开页直接渲染 Markdown（`docs/09`），应用内引用 `docs/09`**

## 决策

选择 **B**。

```bash
dart run tool/gen_privacy_site.dart tool/privacy_site/index.html
```

应用内正文是唯一真相，公开页是它的产物。`scripts/check_docs.sh` 会现场生成一份
到临时文件，与仓库里的 `index.html` 做 `diff`——不一致就让门禁红。

不选 C 的理由：Dart 侧要解析 Markdown 才能渲染，等于引入一个解析器；
而且 `docs/09` 与 `lib/ui/privacy_policy.dart` 仍然需要同步。B 让「同步」这件事
从人工变成脚本，才是根治。

## 后果

- 好：两份正文物理上不可能不一致，门禁每次跑都在验
- 好：隐私政策版本号（`kPrivacyPolicyVersion`）也一并断言与 `docs/09` 一致
- 坏：改了 `privacy_policy.dart` 必须记得跑一次生成脚本再提交。
  忘了的话门禁会红，但**红在提交后**，比线上不一致好
- 中性：`index.html` 进版本库，不构建时生成——商店审核需要一个稳定 URL

## 如何确认

`scripts/check_docs.sh` 的「隐私政策公开页」段：

- 生成临时页 → 与 `tool/privacy_site/index.html` 做 `diff`
- 断言 `kPrivacyPolicyVersion` 与 `docs/09` 的版本号相同
- 断言 4 个关键词（加速度计 / 不落盘 / 48 小时 / 和风天气）在应用内正文与
  `docs/09` 两处都出现

## 更多信息

- 生成器：`tool/gen_privacy_site.dart`
- 部署说明：`tool/privacy_site/README.md`
- 发布待办：`docs/07` P0-3（仍缺公开 URL）
