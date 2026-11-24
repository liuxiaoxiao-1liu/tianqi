/**
 * 晴岚天气 · 和风天气转发层（P0-7）· 自建服务器版
 *
 * 和 worker.js 是同一份逻辑，只是不依赖 Cloudflare：
 * 任何能跑 Node 18+ 的地方都行——轻量应用服务器、家里的群晖、云函数（HTTP 触发）都算。
 *
 * 为什么需要它：App 里的 API KEY 会被编译进 libapp.so，`strings` 就能提取。
 * 把 Key 留在服务端、App 只请求这台机器，才能做到「反编译 APK 拿不到 Key」。
 *
 * 启动：
 *   QWEATHER_HOST=abcxyz.qweatherapi.com \
 *   QWEATHER_KEY=你的KEY \
 *   PORT=8787 \
 *   node tool/proxy/node-server.js
 *
 * 放到线上时建议用 systemd/pm2 常驻，前面套一层 Nginx/Caddy 做 HTTPS
 * （App 只认 https://，明文 http 在 release 包里会被 Android 拦掉）。
 *
 * 只透传下列只读端点，其它路径一律 404（避免被当成通用代理白嫖）。
 */
import http from 'node:http';
import https from 'node:https';
import fs from 'node:fs';

const ALLOWED_PREFIXES = [
  '/weather/v1/current',
  '/weather/v1/hourly',
  '/weather/v1/daily',
  '/airquality/v1/current',
  '/weatheralert/v1/current',
  '/v7/minutely/5m',
  '/geo/v2/city/lookup',
];

/** 每 IP 每分钟请求上限（固定窗口，进程内计数）。0 = 关闭。 */
const PER_MINUTE_LIMIT = Number(process.env.PER_MINUTE_LIMIT ?? 30);

const HOST = process.env.QWEATHER_HOST;
const KEY = process.env.QWEATHER_KEY;
const PORT = Number(process.env.PORT ?? 8787);

/** 可选：给了证书路径就走 HTTPS。release 版 App 禁止明文 HTTP，线上必须开。 */
const TLS_CERT = process.env.TLS_CERT;
const TLS_KEY = process.env.TLS_KEY;

if (!HOST || !KEY) {
  console.error('缺少 QWEATHER_HOST / QWEATHER_KEY 环境变量');
  process.exit(1);
}

/** 固定窗口计数：Map 足够个人规模；重启即清零，不影响防白嫖。 */
const hits = new Map();
function takeToken(ip) {
  if (PER_MINUTE_LIMIT <= 0) return true;
  const window = Math.floor(Date.now() / 60000);
  const key = `${ip}:${window}`;
  const current = hits.get(key) ?? 0;
  if (current >= PER_MINUTE_LIMIT) return false;
  hits.set(key, current + 1);
  // 顺手清掉上一分钟的计数，避免长期运行时 Map 无限增长。
  for (const k of hits.keys()) {
    if (!k.endsWith(`:${window}`) && !k.endsWith(`:${window - 1}`)) hits.delete(k);
  }
  return true;
}

const handler = async (req, res) => {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    res.writeHead(405).end('method not allowed');
    return;
  }

  const url = new URL(req.url ?? '/', `http://${req.headers.host ?? 'localhost'}`);
  if (!ALLOWED_PREFIXES.some((p) => url.pathname.startsWith(p))) {
    res.writeHead(404).end('not found');
    return;
  }

  const ip =
    req.headers['cf-connecting-ip'] ||
    req.headers['x-forwarded-for']?.toString().split(',')[0].trim() ||
    req.socket.remoteAddress ||
    'unknown';
  if (!takeToken(ip)) {
    res.writeHead(429, { 'Retry-After': '60' }).end('rate limited');
    return;
  }

  try {
    const upstream = await fetch(`https://${HOST}${url.pathname}${url.search}`, {
      headers: { 'X-QW-Api-Key': KEY, Accept: 'application/json' },
    });
    const body = Buffer.from(await upstream.arrayBuffer());
    res.writeHead(upstream.status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'public, max-age=60',
      'X-Proxy': 'qinglan-weather',
    });
    res.end(body);
  } catch (error) {
    // 上游不可达时给 App 一个明确的 502，客户端会按「数据源不可达」处理。
    res.writeHead(502).end(`upstream error: ${error?.message ?? error}`);
  }
};

const useTls = Boolean(TLS_CERT && TLS_KEY);
const server = useTls
  ? https.createServer(
      { cert: fs.readFileSync(TLS_CERT), key: fs.readFileSync(TLS_KEY) },
      handler,
    )
  : http.createServer(handler);

server.listen(PORT, () => {
  const scheme = useTls ? 'https' : 'http';
  console.log(`proxy listening on ${scheme}://:${PORT} → https://${HOST}`);
});
