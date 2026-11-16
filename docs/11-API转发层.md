# API 转发层（P0-7）：让 API Key 不再进 APK

> 状态（2026-11-16）：**代码与部署模板已就绪**，剩下的是「部署到你的 Cloudflare 账号并改构建参数」。
> 这一步需要你的账号，无法在仓库内完成。

## 为什么必须做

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

## 风险与后续

- **额度仍在免费池**：转发层只防盗用，不增加额度。商用前需升级和风套餐（P0-9 的一部分）。
- **KV 限频不是强一致**：极端并发会多放行几次，对「防白嫖」够用；要精确配额可换 Durable Objects。
- **自有服务器方案**：若不想用 Cloudflare，同一份 `worker.js` 的转发+白名单逻辑可平移到
  任意 Node/VPS（换成 `node:http` + 反向代理即可），App 侧只认 `QWEATHER_PROXY`。
