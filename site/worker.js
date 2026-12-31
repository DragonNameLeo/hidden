// Injects "What people say" into https://hidden.console.so/ from https://go.console.so/said/hidden.json.
// Only / is routed here via _routes.json. When the feed is missing, slow, wrong or empty, the static page is returned unchanged.
const SAID_URL = 'https://go.console.so/said/hidden.json';
const CACHE_TTL = 300;
const TIMEOUT_MS = 2000;
const MAX_POSTS = 6;
const MAX_WORDS = 280;
const MAX_BY = 80;
const MAX_BODY = 100_000;
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
// C0/C1 controls, line/paragraph separators, BOM and Unicode bidi/direction controls.
const CTRL_BIDI = /[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069\u2028\u2029\ufeff]/g;

const CHANNELS = {
  hn: {
    name: 'Hacker News',
    prefix: 'https://news.ycombinator.com/',
    icon: '<svg class="said-hn" width="14" height="14" viewBox="0 0 24 24" aria-hidden="true"><rect width="24" height="24" fill="#ff6600"/><path d="M7 5.5l5 8.2 5-8.2M12 13.5v5.5" fill="none" stroke="#fff" stroke-width="2.2"/></svg>'
  },
  reddit: {
    name: 'Reddit',
    prefix: 'https://www.reddit.com/',
    icon: '<svg class="said-reddit" width="14" height="14" viewBox="0 0 24 24" fill="#ff4500" aria-hidden="true"><path d="M12 0C5.373 0 0 5.373 0 12c0 3.314 1.343 6.314 3.515 8.485l-2.286 2.286C.775 23.225 1.097 24 1.738 24H12c6.627 0 12-5.373 12-12S18.627 0 12 0Zm4.388 3.199c1.104 0 1.999.895 1.999 1.999 0 1.105-.895 2-1.999 2-.946 0-1.739-.657-1.947-1.539v.002c-1.147.162-2.032 1.15-2.032 2.341v.007c1.776.067 3.4.567 4.686 1.363.473-.363 1.064-.58 1.707-.58 1.547 0 2.802 1.254 2.802 2.802 0 1.117-.655 2.081-1.601 2.531-.088 3.256-3.637 5.876-7.997 5.876-4.361 0-7.905-2.617-7.998-5.87-.954-.447-1.614-1.415-1.614-2.538 0-1.548 1.255-2.802 2.803-2.802.645 0 1.239.218 1.712.585 1.275-.79 2.881-1.291 4.64-1.365v-.01c0-1.663 1.263-3.034 2.88-3.207.188-.911.993-1.595 1.959-1.595Zm-8.085 8.376c-.784 0-1.459.78-1.506 1.797-.047 1.016.64 1.429 1.426 1.429.786 0 1.371-.369 1.418-1.385.047-1.017-.553-1.841-1.338-1.841Zm7.406 0c-.786 0-1.385.824-1.338 1.841.047 1.017.634 1.385 1.418 1.385.785 0 1.473-.413 1.426-1.429-.046-1.017-.721-1.797-1.506-1.797Zm-3.703 4.013c-.974 0-1.907.048-2.77.135-.147.015-.241.168-.183.305.483 1.154 1.622 1.964 2.953 1.964 1.33 0 2.47-.81 2.953-1.964.057-.137-.037-.29-.184-.305-.863-.087-1.795-.135-2.769-.135Z"/></svg>'
  },
  x: {
    name: 'X',
    prefix: 'https://x.com/',
    icon: '<svg class="said-x" width="14" height="14" viewBox="0 0 24 24" aria-hidden="true"><path d="M14.234 10.162 22.977 0h-2.072l-7.591 8.824L7.251 0H.258l9.168 13.343L.258 24H2.33l8.016-9.318L16.749 24h6.993zm-2.837 3.299-.929-1.329L3.076 1.56h3.182l5.965 8.532.929 1.329 7.754 11.09h-3.182z"/></svg>'
  },
  threads: {
    name: 'Threads',
    prefix: 'https://www.threads.com/',
    icon: '<svg class="said-threads" width="14" height="14" viewBox="0 0 24 24" aria-hidden="true"><path d="M12.186 24h-.007c-3.581-.024-6.334-1.205-8.184-3.509C2.35 18.44 1.5 15.586 1.472 12.01v-.017c.03-3.579.879-6.43 2.525-8.482C5.845 1.205 8.6.024 12.18 0h.014c2.746.02 5.043.725 6.826 2.098 1.677 1.29 2.858 3.13 3.509 5.467l-2.04.569c-1.104-3.96-3.898-5.984-8.304-6.015-2.91.022-5.11.936-6.54 2.717C4.307 6.504 3.616 8.914 3.589 12c.027 3.086.718 5.496 2.057 7.164 1.43 1.783 3.631 2.698 6.54 2.717 2.623-.02 4.358-.631 5.8-2.045 1.647-1.613 1.618-3.593 1.09-4.798-.31-.71-.873-1.3-1.634-1.75-.192 1.352-.622 2.446-1.284 3.272-.886 1.102-2.14 1.704-3.73 1.79-1.202.065-2.361-.218-3.259-.801-1.063-.689-1.685-1.74-1.752-2.964-.065-1.19.408-2.285 1.33-3.082.88-.76 2.119-1.207 3.583-1.291a13.853 13.853 0 0 1 3.02.142c-.126-.742-.375-1.332-.75-1.757-.513-.586-1.308-.883-2.359-.89h-.029c-.844 0-1.992.232-2.721 1.32L7.734 7.847c.98-1.454 2.568-2.256 4.478-2.256h.044c3.194.02 5.097 1.975 5.287 5.388.108.046.216.094.321.142 1.49.7 2.58 1.761 3.154 3.07.797 1.82.871 4.79-1.548 7.158-1.85 1.81-4.094 2.628-7.277 2.65Zm1.003-11.69c-.242 0-.487.007-.739.021-1.836.103-2.98.946-2.916 2.143.067 1.256 1.452 1.839 2.784 1.767 1.224-.065 2.818-.543 3.086-3.71a10.5 10.5 0 0 0-2.215-.221z"/></svg>'
  }
};

export const esc = (s) => s
  .replace(/&/g, '&amp;')
  .replace(/</g, '&lt;')
  .replace(/>/g, '&gt;')
  .replace(/"/g, '&quot;')
  .replace(/'/g, '&#39;');

export function cleanText(s, max) {
  if (typeof s !== 'string') return '';
  const flat = s.replace(/[\r\n\t]+/g, ' ').replace(CTRL_BIDI, '').replace(/ +/g, ' ').trim();
  const chars = [...flat];
  return (chars.length > max ? chars.slice(0, max).join('') : flat).trim();
}

export function checkUrl(url, prefix) {
  if (typeof url !== 'string' || !url.startsWith(prefix)) return null;
  if (/[\u0000-\u001f\u007f\s\\]/.test(url)) return null;
  let parsed;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.protocol !== 'https:') return null;
  if (`${parsed.origin}/` !== prefix) return null;
  if (parsed.username || parsed.password) return null;
  return url;
}

export function formatMonth(day, now = Date.now()) {
  if (day === null || day === undefined || day === '') return '';
  if (typeof day !== 'string') return null;
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(day);
  if (!m) return null;
  const y = Number(m[1]), mo = Number(m[2]), d = Number(m[3]);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  const t = Date.UTC(y, mo - 1, d);
  const dt = new Date(t);
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== mo - 1 || dt.getUTCDate() !== d) return null;
  if (t > now + 86_400_000) return null;
  return `${MONTHS[mo - 1]} ${y}`;
}

export function renderPost(raw, now = Date.now()) {
  if (!raw || typeof raw !== 'object') return null;
  const ch = Object.prototype.hasOwnProperty.call(CHANNELS, raw.channel) ? CHANNELS[raw.channel] : null;
  if (!ch) return null;
  const url = checkUrl(raw.url, ch.prefix);
  if (!url) return null;
  const words = cleanText(raw.words, MAX_WORDS);
  const by = cleanText(raw.by, MAX_BY);
  if (!words || !by) return null;
  const month = formatMonth(raw.day, now);
  if (month === null) return null;
  let pts = 0;
  if (raw.points !== null && raw.points !== undefined) {
    if (typeof raw.points !== 'number' || !Number.isInteger(raw.points) || raw.points < 0) return null;
    pts = raw.points;
  }
  const num = String(pts).replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  const place = pts > 0 ? `${num} ${pts === 1 ? 'point' : 'points'} on ${ch.name}` : ch.name;
  const label = month ? `${place}, ${month}` : place;
  return `<li><p class="said-q">${esc(words)}</p><p class="said-by"><span class="said-who">${ch.icon}<span>${esc(by)}</span></span><a href="${esc(url)}" rel="noopener nofollow">${esc(label)}</a></p></li>`;
}

export function renderSection(data, now = Date.now()) {
  if (!data || typeof data !== 'object' || !Array.isArray(data.posts)) return '';
  const items = [];
  for (const raw of data.posts) {
    if (items.length >= MAX_POSTS) break;
    const item = renderPost(raw, now);
    if (item) items.push(item);
  }
  if (!items.length) return '';
  return `\n<h2>What people say</h2>\n<ul class="said">${items.join('\n')}</ul>`;
}

export async function fetchSaid({ url = SAID_URL, fetcher = fetch, cache, ctx, timeoutMs = TIMEOUT_MS, now } = {}) {
  const cacheKey = new Request(url, { method: 'GET' });
  if (cache && typeof cache.match === 'function') {
    try {
      const hit = await cache.match(cacheKey);
      if (hit) return await hit.text();
    } catch {}
  }
  let html = '';
  const ac = new AbortController();
  const timer = setTimeout(() => ac.abort(), timeoutMs);
  try {
    const res = await fetcher(url, {
      method: 'GET',
      redirect: 'manual',
      signal: ac.signal,
      headers: { Accept: 'application/json' },
      cf: { cacheTtl: CACHE_TTL, cacheEverything: true }
    });
    if (res && res.status === 200) {
      const len = Number(res.headers && res.headers.get('content-length'));
      if (!len || len <= MAX_BODY) {
        const text = await res.text();
        if (text.length <= MAX_BODY) html = renderSection(JSON.parse(text), now);
      } else if (res.body && typeof res.body.cancel === 'function') {
        res.body.cancel().catch(() => {});
      }
    } else if (res && res.body && typeof res.body.cancel === 'function') {
      res.body.cancel().catch(() => {});
    }
  } catch {
    html = '';
  } finally {
    clearTimeout(timer);
  }
  if (cache && typeof cache.put === 'function') {
    const entry = new Response(html, {
      status: 200,
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': `public, max-age=${CACHE_TTL}`
      }
    });
    const put = Promise.resolve().then(() => cache.put(cacheKey, entry)).catch(() => {});
    if (ctx && typeof ctx.waitUntil === 'function') ctx.waitUntil(put);
    else await put;
  }
  return html;
}

export async function handleRequest(request, env, ctx, opts = {}) {
  const url = new URL(request.url);
  if (request.method !== 'GET' || (url.pathname !== '/' && url.pathname !== '/index.html')) {
    return env.ASSETS.fetch(request);
  }
  const saidUrl = opts.saidUrl || (env && env.SAID_URL) || SAID_URL;
  // Not caches.default: fetch() fills that one with the raw feed under the same address.
  const cache = opts.cache !== undefined ? opts.cache : await Promise.resolve().then(() => caches.open('said')).catch(() => null);
  let [asset, section] = await Promise.all([
    env.ASSETS.fetch(request),
    fetchSaid({ url: saidUrl, fetcher: opts.fetcher || fetch, cache, ctx, timeoutMs: opts.timeoutMs ?? TIMEOUT_MS, now: opts.now })
  ]);
  if (section && asset.status === 304) {
    // The ETag is the one of the static file. It says nothing about the posts, so ask for the whole page.
    const headers = new Headers(request.headers);
    headers.delete('If-None-Match');
    headers.delete('If-Modified-Since');
    asset = await env.ASSETS.fetch(new Request(request.url, { headers }));
  }
  if (!section || asset.status !== 200) return asset;
  const type = asset.headers.get('content-type') || '';
  if (!type.toLowerCase().includes('text/html')) return asset;
  const Rewriter = opts.HTMLRewriter || (typeof HTMLRewriter !== 'undefined' ? HTMLRewriter : null);
  if (!Rewriter) return asset;
  asset = new Response(asset.body, asset);
  asset.headers.delete('ETag');
  asset.headers.delete('Last-Modified');
  let inserted = false;
  return new Rewriter()
    .on('main ul.feat', {
      element(el) {
        if (inserted) return;
        inserted = true;
        el.after(section, { html: true });
      }
    })
    .transform(asset);
}

export default {
  fetch(request, env, ctx) {
    return handleRequest(request, env, ctx);
  }
};
