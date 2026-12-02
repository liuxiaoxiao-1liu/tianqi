# 项目长期记忆（天气 App）

## 构建与测试（本机环境相关，会让命令直接失败）

- **跑 `flutter test` 必须先改临时目录**：本机 `/tmp` 是 10MB tmpfs，默认会在编译阶段报
  `FileSystemException: writeFrom failed ... output.dill: No space left on device` 然后崩（看起来像编译器 bug，
  实际是磁盘满）。

- **还必须临时停掉 HTTP 代理**：本机 `http_proxy=http://127.0.0.1:42703`，`flutter_tester` 与测试宿主之间
  走本地 WebSocket，会被代理劫持，报
  `Unable to connect to flutter_tester process: WebSocketException: Invalid WebSocket upgrade request`。
  这个报错完全看不出是代理问题，容易误判成测试代码坏了。

- 能跑通的完整命令（记这一条就够）：

  ```bash
  source scripts/env.sh
  export TMPDIR=/home/maotouying/.cache/flutter-tmp
  unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
  export no_proxy=localhost,127.0.0.1
  flutter test            # 单跑某文件：flutter test test/xxx_test.dart
  ```

- `flutter analyze` 两个坑都不受影响（不写大临时文件、不起 tester 进程），可以放心频繁跑。
- Flutter 会提示「running flutter as root」，可忽略，功能正常。

## 并发编辑约定

- 这个仓库有时会有**多个会话/多人同时改**（2026-11-16 晚就出现过：一边在改隐私文案，另一边在接线
  S-04 成本守门 + 首启同意页）。动手前先看 `git status` 和文件 mtime；
  发现某文件几分钟内被改过，就不要动它，先读、后报，避免互相覆盖。
- 也常出现「代码+文档都改完但没提交」的停顿点（2026-11-20 的桌面小组件/深色模式）。
  接手时先跑门禁复验，能直接收编的先提交，不要重复实现。

## 规格编号（新增模块前必查）

- 算法/交互编号是**全局唯一**的，不能复用：`U-01…U-10` 已排满
  （U-08 = 列表错峰动画 `lib/ui/motion/u08_stagger.dart`，不是布局；U-10 = 大屏双列），
  `L-01…L-09` 已排满（L-09 = 城市分组）。下一个 UI 号从 U-11 起，搜索类从 L-10 起。
- 文档门禁的规则编号 `R1–R15` 与 `docs/README.md` 的「机械规则」表**逐条对应**，
  门禁结尾做集合对账：写了没实现、实现了没写都红。加规则 = 改 README 表 + 改
  `scripts/check_docs.sh` + 跑 `bash scripts/check_docs.sh --self-test`。
- **别写行号**：引用文档按小节/规则编号定位，行号一改就失效（这条规则本身也被 R11 机械检查）。

## 隐私相关（改动前必读）

- 隐私文案是**跨文件承诺**：`lib/ui/strings.dart`（摘要）、`lib/ui/privacy_policy.dart`（正文）、
  `AndroidManifest.xml`（`allowBackup`）三处必须一致，`test/ui/legal_sections_test.dart` 有断言守着。
- 实现事实：`Snapshot.toCacheJson()` 写入含 lat/lon 的 `location`；`LocationService` 另存
  `location:lastKnown` 48h；加速度计只做视差、不落盘；坐标会发给和风接口（查天气必需，政策页已披露）。

## 保密文件（永不入库，R15 机械检查）

以下文件只存在于本机，`.gitignore` 已覆盖，门禁 R15 会同时检查「已忽略」和「未被跟踪」：

| 文件 | 内容 |
|---|---|
| `tool/qweather.env` | 和风 API Host / KEY（真实凭据） |
| `android/key.properties` | release 签名口令 |
| `*.jks` / `*.keystore` | 签名证书 |
| `tool/proxy/node_modules/` | 转发层依赖目录（体积大、非源码） |

- 公开仓库：`https://github.com/liuxiaoxiao-1liu/tianqi`（public，master）。
- 提交前自检：`bash scripts/check_docs.sh`（含 R15）；推送前再看一遍 `git status` 里不该出现上述文件。
- 若曾误提交：不能只删文件，必须重写历史（`git filter-repo`）并立即轮换凭据。
