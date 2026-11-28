# API 转发层（历史 · 已停用）

> **本文是历史材料，不是现行依据。** 归档日期：2026-11-28。
>
> 状态：**已停用**，改用和风官方的「Android 应用限制」保护 Key（见下文「为什么改方案」）。
>
> **代码路径仍然保留**：`QWeatherConfig.proxyBase`（`--dart-define=QWEATHER_PROXY=...`）
> 与 `tool/proxy/` 下的转发模板都还在，只是默认不用。若日后需要「换 Key 不重新发版」
> 或「服务端统一限频」，这份 8443 端口的部署说明仍然可以照做。
> 当前的 Key 保护方案见 [ADR-0001](../decisions/0001-single-weather-provider.md) 与根 README。
>
> 曾部署并验证过：`https://177.3.89.49:8443`（Let's Encrypt 给纯 IP 签 160 小时短证书 +
> systemd 定时续期；443 端口留给服务器上既有的 xray，转发层走 8443，互不影响）。

## 为什么改方案（2026-11-24）

转发层的方案本身没问题，但对个人自用版代价过高：

| | 转发层 | 和风 Android 应用限制（现行） |
|---|---|---|
| 需要服务器 | 要，且要一直在线 | **不要** |
| 证书续期 | 每 160 小时一次，端口 80 必须常开 | 无 |
| 额外限频 | 自己实现（实测 30 次/分钟就会误伤正常刷新） | 无，走和风自己的配额 |
| 可用性 | 服务器挂了 App 就没数据 | 直连和风，少一跳 |

「Android 应用限制」是官方文档里推荐的做法：在控制台登记**包名 + 签名证书 SHA-1**，
请求时带上 `X-Android-Package-Name` 与 `X-Android-Cert`，两个值都匹配才放行。
即使 Key 被从 `libapp.so` 里 `strings` 提取出来，装进别人的 APK 也用不了——
攻击者拿不到你的签名私钥。
见 https://dev.qweather.com/docs/best-practices/security-guidelines/#android-apps

实现：`lib/data/api/app_identity.dart` + `android/.../AppIdentity.kt`，
启动时经 MethodChannel 读一次包名与签名指纹，并入请求头。

## 为什么原本要做

`--dart-define=QWEATHER_KEY=...` 会被编译进 `libapp.so`。任何人拿到 APK 都能：

```bash
unzip -p app-release.apk lib/arm64-v8a/libapp.so | strings | grep -i qweather
```

拿到 Key 后就能白嫖你的额度——免费额度共享，别人刷爆你就没数据了。
转发层把 Key 留在服务端，APK 里只剩一个自己的域名。

## 架构

```
App ──(坐标/城市名, 无 Key)──> 你的 Worker ──(X-QW-Api-Key)──> 和风 API
                                  │
                                  ├─ 只放行 7 个只读端点
                                  ├─ 按 IP 限频（KV，固定窗口）
                                  └─ 60s 边缘缓存（省额度）
```

好处：
- 反编译 APK 搜不到 Key；
- 换 Key / 换套餐只改服务端，不用重新发版；
- 被刷时可以在服务端一键限频/封禁，不用等下个版本；
- 顺带获得一层缓存（同一城市 1 分钟内重复请求不打到和风）。

## 部署（Cloudflare Workers）

```bash
cd tool/proxy
npm i
npx wrangler login

# 可选：按 IP 限频（不做也能用，只是没有限频）
npx wrangler kv namespace create RATE_LIMIT
# 把输出的 id 填进 wrangler.toml 的 [[kv_namespaces]] 并取消注释

npx wrangler secret put QWEATHER_HOST   # 形如 abcxyz.qweatherapi.com
npx wrangler secret put QWEATHER_KEY    # 和风控制台的 API KEY
npx wrangler deploy
```

部署成功会得到一个 `https://qinglan-weather.<你的子域>.workers.dev`。

自测（应返回和风 JSON，且响应头有 `X-Proxy: qinglan-weather`）：

```bash
curl -i "https://qinglan-weather.<子域>.workers.dev/weather/v1/current/30.29/120.16"
curl -i "https://qinglan-weather.<子域>.workers.dev/geo/v2/city/lookup?location=杭州"
curl -i "https://qinglan-weather.<子域>.workers.dev/some/other/path"   # 期望 404
```

## App 侧：改一个构建参数

```bash
flutter build apk --release --split-per-abi \
  --target-platform android-arm64,android-arm \
  --dart-define=QWEATHER_HOST="$QWEATHER_HOST" \
  --dart-define=QWEATHER_PROXY="https://qinglan-weather.<子域>.workers.dev"
```

注意：**不再传 `QWEATHER_KEY`**。`QWeatherConfig.isConfigured` 在「有 Host 且有
Proxy」时即视为已配置；走代理时请求头不带 `X-QW-Api-Key`（`QWeatherApi.usesProxy`）。

`scripts/build_release.sh` 现已支持：

```bash
QWEATHER_PROXY=https://... scripts/build_release.sh   # 代理模式
scripts/build_release.sh                              # 无 PROXY → 直连（仅自用/调试）
```

## 验收

```bash
# 1. APK 里搜不到 Key（应为空）
KEY=$(grep '^QWEATHER_KEY=' tool/qweather.env | cut -d= -f2-)
unzip -p build/app/outputs/flutter-apk/app-arm64-v8a-release.apk \
  lib/arm64-v8a/libapp.so | strings | grep -F "$KEY" || echo "OK: APK 内无 Key"

# 2. 换 Key 不需要发版：改 Worker secret 后立即生效
npx wrangler secret put QWEATHER_KEY
```

## 现行部署（2026-11-24，自建服务器）

服务器 `177.3.89.49`（东京，Ubuntu 24.04）。**443 被既有的 xray 占用（伪装 www.apple.com），
转发层因此走 8443，两者互不影响。**

| 项 | 值 |
|---|---|
| 服务地址 | `https://177.3.89.49:8443` |
| 证书 | Let's Encrypt IP 证书，SAN=`IP Address:177.3.89.49`，160 小时有效 |
| 续期 | `certbot-qinglan-renew.timer`，每天 03:17（±10 分钟随机）；续期后 deploy-hook 自动重启服务 |
| 进程 | `systemctl status qinglan-proxy`（`/opt/qinglan-proxy/node-server.js`，Node 20） |
| 密钥 | `/opt/qinglan-proxy/.env`（600），**只在服务器上**，APK 内不存在 |
| 日志 | `journalctl -u qinglan-proxy -f` |

构建（不再传 `QWEATHER_KEY`）：

```bash
# tool/qweather.env 里已有 QWEATHER_PROXY=https://177.3.89.49:8443
bash scripts/build_release.sh      # 输出「凭据模式：转发层（APK 不含 API KEY）」
```

### 已验证（2026-11-24）

```
APK 全包 414 个文件搜 Key        命中 0 次
APK 内 libapp.so 搜 Key          命中 0 次
APK 内含代理地址                  https://177.3.89.49:8443
外网严格校验证书（ssl_verify=0）  200
四个业务端点 + geo 搜索           全部 200
白名单外路径 404 / POST 405       通过
Dart HttpClient（App 同一条路径） 200 + X-Proxy 头
证书续期 dry-run                 成功
```

### 注意

- **IP 证书只有 160 小时有效期**，续期依赖 80 端口做 HTTP-01 验证。**不要关 80 端口**，
  否则续期失败、7 天后 App 全部连不上。`ufw allow 80/tcp` 必须保留。
- 证书绑定的是 IP，**换服务器 IP 就要重新签**。
- `/etc/letsencrypt/renewal-hooks/deploy/blog.sh` 是一个历史遗留钩子（指向已不存在的
  `/opt/blog/v2-Ghost方案/`），每次续期都会报错但**不影响续期本身**；建议删掉或修好。
- 想换成域名（更稳、可换 IP）：买域名 → 加 Cloudflare → Worker 或本机 Caddy，
  客户端只改 `QWEATHER_PROXY` 一个参数，不用改代码。

## 风险与后续

- **额度仍在免费池**：转发层只防盗用，不增加额度。商用前需升级和风套餐（P0-9 的一部分）。
- **KV 限频不是强一致**：极端并发会多放行几次，对「防白嫖」够用；要精确配额可换 Durable Objects。
- **自有服务器方案**：见下节 `node-server.js`，App 侧只认 `QWEATHER_PROXY`，换宿主机不用改客户端。

---

## 国内可达性：`*.workers.dev` 直连不通（2026-11-24 实测）

Worker 已按上面的步骤部署成功（`wrangler deploy` 返回
`https://qinglan-weather.qinglan-weather.workers.dev`，Version ID `b8e079d5`），
但**从国内网络打不开**：

```bash
$ curl -s -o /dev/null -w '%{http_code}\n' https://qinglan-weather.qinglan-weather.workers.dev/weather/v1/current/24.49/118.14
000                      # 超时

$ getent hosts qinglan-weather.qinglan-weather.workers.dev
2001::9df0:d08           # 假地址（2001::/32 是 Teredo 段，典型的 DNS 污染特征）

$ curl -sv --resolve qinglan-weather.qinglan-weather.workers.dev:443:104.16.0.1 https://...
* TLS handshake, Client hello (1):
* OpenSSL SSL_connect: 连接被对方重置        # 换成正确的 Cloudflare IP 也照样在握手中被重置
```

绕开 DNS（直接用 Cloudflare 的 anycast IP）仍然在 TLS ClientHello 就被重置，
说明拦的是 **SNI 里的 `workers.dev`**，不是解析问题。国内用户（没有代理的绝大多数人）
装了这个包只会看到「数据源不可达」。

**结论：转发层必须落在一个国内可直连的域名上。** 两条路：

| 方案 | 需要什么 | 打通时间 | 说明 |
|---|---|---|---|
| A. 自有域名绑到 Worker | 一个域名（¥10–40/年），加到 Cloudflare | 10 分钟 | Worker 代码不用改，`Domains & Routes` 加一条自定义域名即可；新域名通常不触发 SNI 拦截 |
| B. 自建服务器 / 云函数 | 一台境内轻量服务器（或腾讯云 SCF、阿里云 FC） | 30–60 分钟 | 跑下面的 `node-server.js`；境内机房天然可达，也正好是 **ICP 备案**要求的那台机器 |

两条路都需要一个域名，而**域名 + 境内服务器本来就是备案（P0-9）的必要条件**，
所以建议把「天气转发」和「隐私政策页（P0-3）」都挂到同一个域名下，一次做完。

## 自建版：`node-server.js`

和 `worker.js` 同一份逻辑（白名单 + 按 IP 限频 + 60s 缓存响应头），不依赖 Cloudflare：

```bash
QWEATHER_HOST=abcxyz.qweatherapi.com \
QWEATHER_KEY=你的KEY \
PORT=8787 \
node tool/proxy/node-server.js
```

线上用 systemd / pm2 常驻，前面套 Caddy 或 Nginx 出 HTTPS（App 只认 `https://`，
release 包里明文 http 会被 Android 的 cleartext 策略拦掉）。

本地自测（2026-11-24 实测通过：200 + `X-Proxy` 头 + 真实和风 JSON、白名单外 404、POST 405）：

```bash
curl -i "http://127.0.0.1:8787/weather/v1/current/24.49/118.14"
curl -i "http://127.0.0.1:8787/geo/v2/city/lookup?location=湖里"
```
