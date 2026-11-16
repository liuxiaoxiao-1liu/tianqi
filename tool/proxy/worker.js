/**
 * 晴岚天气 · 和风天气转发层（P0-7）
 *
 * 为什么需要它：App 里的 API KEY 会被编译进 libapp.so，`strings` 就能提取，
 * 发布版必然被白嫖额度。把 Key 留在服务端、App 只请求这个 Worker，就能做到
 * 「反编译 APK 拿不到 Key」「换 Key 不用重新发版」。
 *
 * 部署（Cloudflare Workers，免费额度足够个人/小规模）：
 *   1. npm i -g wrangler && wrangler login
 *   2. wrangler kv namespace create RATE_LIMIT      # 可选：按 IP 限频
 *   3. wrangler secret put QWEATHER_HOST            # 形如 abcxyz.qweatherapi.com
 *   4. wrangler secret put QWEATHER_KEY             # 和风控制台的 API KEY
 *   5. wrangler deploy
 *
 * 只透传下列只读端点，其它路径一律 404（避免被当成通用代理白嫖）。
 */

const ALLOWED_PREFIXES = [
  '/weather/v1/current',
  '/weather/v1/hourly',
  '/weather/v1/daily',
  '/airquality/v1/current',
  '/weatheralert/v1/current',
  '/v7/minutely/5m',
  '/geo/v2/city/lookup',
];

/** 每 IP 每分钟请求上限（固定窗口）。0 = 关闭。 */
const PER_MINUTE_LIMIT = 30;

export default {
  async fetch(request, env, ctx) {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response('method not allowed', { status: 405 });
    }

    const url = new URL(request.url);
    if (!ALLOWED_PREFIXES.some((p) => url.pathname.startsWith(p))) {
      return new Response('not found', { status: 404 });
    }

    const clientIp =
      request.headers.get('CF-Connecting-IP') ||
      request.headers.get('X-Forwarded-For') ||
      'unknown';

    if (PER_MINUTE_LIMIT > 0 && env.RATE_LIMIT) {
      const allowed = await takeToken(env, clientIp);
      if (!allowed) {
        return new Response('rate limited', {
          status: 429,
          headers: { 'Retry-After': '60' },
        });
      }
    }

    const target = new URL(url.pathname + url.search, `https://${env.QWEATHER_HOST}`);

    // 客户端即使带了 Key 也不转发：一律用服务端凭据，避免泄露/串用。
    const upstream = await fetch(target.toString(), {
      method: 'GET',
      headers: {
        'X-QW-Api-Key': env.QWEATHER_KEY,
        Accept: 'application/json',
      },
      // 60s 边缘缓存：同一城市短时间内重复请求不打到和风，省额度。
      cf: { cacheTtl: 60, cacheEverything: true },
    });

    const headers = new Headers(upstream.headers);
    headers.set('Cache-Control', 'public, max-age=60');
    headers.set('X-Proxy', 'qinglan-weather');
    return new Response(upstream.body, {
      status: upstream.status,
      headers,
    });
  },
};

/**
 * 固定窗口计数（KV 实现，无需 Durable Objects）。
 * KV 不是强一致：极端并发下可能多放行几次，对限频目的足够。
 */
async function takeToken(env, ip) {
  const window = Math.floor(Date.now() / 60000);
  const key = `rl:${ip}:${window}`;
  const current = Number((await env.RATE_LIMIT.get(key)) || '0');
  if (current >= PER_MINUTE_LIMIT) return false;
  // 保留 2 分钟，过期自动清理。
  await env.RATE_LIMIT.put(key, String(current + 1), { expirationTtl: 120 });
  return true;
}
