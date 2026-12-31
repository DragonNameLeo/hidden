// said-test.js: what worker.js does with the answer of go.console.so: posts, none, a wrong or slow answer, no answer.
//
//   node --test site/test/said-test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { pathToFileURL } = require('url');
const { build } = require('../build.js');

const WORKER_SRC = path.join(__dirname, '..', 'worker.js');
const OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'hb-said-'));
build(OUT);
const HIDDEN_HTML = fs.readFileSync(path.join(OUT, 'index.html'));
fs.rmSync(OUT, { recursive: true, force: true });

let workerMod;
const loadWorker = async () => (workerMod ||= await import(pathToFileURL(WORKER_SRC).href));

// Minimal HTMLRewriter stand-in for Node: handles .on('main ul.feat', { element }).after(html, { html: true }).
class FakeHTMLRewriter {
  constructor() {
    this.handlers = [];
  }
  on(selector, handler) {
    this.handlers.push([selector, handler]);
    return this;
  }
  transform(res) {
    const handlers = this.handlers;
    return res.text().then((body) => {
      let out = body;
      for (const [selector, handler] of handlers) {
        if (selector !== 'main ul.feat') continue;
        let suffix = '';
        handler.element({
          after(chunk, opts) {
            assert.deepEqual(opts, { html: true });
            suffix += chunk;
          }
        });
        const match = out.match(/<ul class="feat">[\s\S]*?<\/ul>/);
        assert.ok(match, 'expected <ul class="feat"> in index.html');
        const end = match.index + match[0].length;
        out = out.slice(0, end) + suffix + out.slice(end);
      }
      const headers = new Headers(res.headers);
      headers.delete('content-length');
      return new Response(out, { status: res.status, headers });
    });
  }
}

function makeEnv(html = HIDDEN_HTML, extra = {}) {
  return {
    ...extra,
    ASSETS: {
      async fetch() {
        return new Response(html, {
          status: 200,
          headers: {
            'Content-Type': 'text/html; charset=utf-8',
            'Content-Security-Policy': "default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; form-action https://letters.console.so",
            'X-Content-Type-Options': 'nosniff',
            'Referrer-Policy': 'strict-origin-when-cross-origin'
          }
        });
      }
    }
  };
}

function makeCache() {
  const store = new Map();
  return {
    store,
    async match(req) {
      const hit = store.get(req.url);
      return hit ? hit.clone() : undefined;
    },
    async put(req, res) {
      store.set(req.url, res.clone());
    }
  };
}

async function withServer(handler, fn) {
  const server = http.createServer(handler);
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${server.address().port}`;
  try {
    return await fn(base);
  } finally {
    server.close();
  }
}

test('said: good answer inserts What people say between What it does and Settings, with all four channels', async () => {
  const { handleRequest } = await loadWorker();
  let seenHeaders = null;
  const payload = {
    posts: [
      { channel: 'hn', by: 'spiantino', url: 'https://news.ycombinator.com/item?id=1', words: 'Stats + Hidden Bar + Brave are my first 3 downloads on any new Mac', day: '2025-01-30', points: null },
      { channel: 'hn', by: 'luckman212', url: 'https://news.ycombinator.com/item?id=2', words: 'Hidden Bar: macOS utility to hide unused menu bar icons, written in Swift', day: '2019-12-10', points: 133 },
      { channel: 'reddit', by: 'macfan', url: 'https://www.reddit.com/r/macapps/comments/abc/hidden/', words: 'Simple and stays out of the way.', day: '2025-03-04', points: 1 },
      { channel: 'x', by: 'alice', url: 'https://x.com/alice/status/123', words: 'Clean menu bar again.', day: '2025-02-11', points: 0 },
      { channel: 'threads', by: 'bob', url: 'https://www.threads.com/@bob/post/xyz', words: 'Still my favourite menu bar utility.', day: '2025-04-20', points: 2500 }
    ]
  };
  await withServer((req, res) => {
    seenHeaders = req.headers;
    res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(payload));
  }, async (base) => {
    const req = new Request('https://hidden.console.so/', {
      headers: { Cookie: 'secret=1', Authorization: 'Bearer nope', 'X-Forwarded-For': '1.2.3.4' }
    });
    const res = await handleRequest(req, makeEnv(), null, {
      saidUrl: `${base}/said/hidden.json`,
      cache: null,
      HTMLRewriter: FakeHTMLRewriter,
      now: Date.UTC(2026, 11, 29)
    });
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('content-security-policy'), "default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; form-action https://letters.console.so");
    // Visitor headers are never forwarded to go.console.so.
    assert.equal(seenHeaders.cookie, undefined);
    assert.equal(seenHeaders.authorization, undefined);
    assert.equal(seenHeaders['x-forwarded-for'], undefined);

    const html = await res.text();
    const featEnd = html.indexOf('</ul>', html.indexOf('<ul class="feat">'));
    const saidStart = html.indexOf('<h2>What people say</h2>');
    const settingsStart = html.indexOf('<h2>Settings that stay simple</h2>');
    assert.ok(featEnd > 0 && saidStart > featEnd && settingsStart > saidStart);

    assert.match(html, /<a href="https:\/\/news\.ycombinator\.com\/item\?id=1" rel="noopener nofollow">Hacker News, Jan 2025<\/a>/);
    assert.match(html, /<a href="https:\/\/news\.ycombinator\.com\/item\?id=2" rel="noopener nofollow">133 points on Hacker News, Dec 2019<\/a>/);
    assert.match(html, /<a href="https:\/\/www\.reddit\.com\/r\/macapps\/comments\/abc\/hidden\/" rel="noopener nofollow">1 point on Reddit, Mar 2025<\/a>/);
    assert.match(html, /<a href="https:\/\/x\.com\/alice\/status\/123" rel="noopener nofollow">X, Feb 2025<\/a>/);
    assert.match(html, /<a href="https:\/\/www\.threads\.com\/@bob\/post\/xyz" rel="noopener nofollow">2,500 points on Threads, Apr 2025<\/a>/);

    // Must stay within the strict CSP: no script, no inline style, no event handlers, no external src.
    assert.doesNotMatch(html, /<script|<style|\sstyle\s*=|\son\w+\s*=|javascript:/i);
    assert.doesNotMatch(html, /\ssrc="https?:/i);
  });
});

test('said: empty or invalid JSON leaves the page byte for byte unchanged', async () => {
  const { handleRequest } = await loadWorker();
  for (const body of [JSON.stringify({ posts: [] }), '{}', 'not json at all']) {
    let rewriterCalled = false;
    class GuardRewriter {
      on() { rewriterCalled = true; return this; }
      transform(r) { rewriterCalled = true; return r; }
    }
    await withServer((req, res) => {
      res.writeHead(200, { 'Content-Type': 'application/json' }).end(body);
    }, async (base) => {
      const res = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, {
        saidUrl: `${base}/said/hidden.json`,
        cache: null,
        HTMLRewriter: GuardRewriter
      });
      const buf = Buffer.from(await res.arrayBuffer());
      assert.equal(Buffer.compare(buf, HIDDEN_HTML), 0, `unchanged for ${body}`);
      assert.equal(rewriterCalled, false);
    });
  }
});

test('said: escapes HTML, strips control and direction letters, caps at 280 chars and 6 posts', async () => {
  const { renderSection } = await loadWorker();
  const longEmoji = 'a'.repeat(279) + '😀' + 'extra';
  const posts = [
    {
      channel: 'hn',
      by: '<b>evil</b>\u202e\u0007',
      url: 'https://news.ycombinator.com/item?id=10',
      words: '<script>alert("x")</script>\u202e\u200f\u0000\nline\ttwo & \'ok\'',
      day: '2025-01-15',
      points: null
    },
    {
      channel: 'x',
      by: 'longuser',
      url: 'https://x.com/longuser/status/1',
      words: longEmoji,
      day: '2025-02-01',
      points: null
    },
    ...Array.from({ length: 6 }, (_, i) => ({
      channel: 'reddit',
      by: `user${i}`,
      url: `https://www.reddit.com/r/mac/comments/${i}/`,
      words: `Post number ${i}`,
      day: '2025-03-01',
      points: null
    }))
  ];
  const html = renderSection({ posts }, Date.UTC(2026, 11, 29));
  assert.doesNotMatch(html, /<script|<b>|[\u0000-\u0008\u000b-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]/);
  assert.ok(html.includes('&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; line two &amp; &#39;ok&#39;'));
  assert.ok(html.includes('&lt;b&gt;evil&lt;/b&gt;'));
  // 279 'a' + 1 emoji = 280 Unicode code points, no broken surrogate, no 'extra'.
  assert.ok(html.includes(`<p class="said-q">${'a'.repeat(279)}😀</p>`));
  assert.ok(!html.includes('extra'));
  // Capped at 6 posts total.
  assert.equal((html.match(/<li>/g) || []).length, 6);
});

test('said: drops javascript:, wrong host, http, host confusion, future dates and bad types', async () => {
  const { renderSection } = await loadWorker();
  const bad = [
    { channel: 'hn', by: 'a', url: 'javascript:alert(1)', words: 'hi', day: '2025-01-01', points: null },
    { channel: 'hn', by: 'a', url: 'http://news.ycombinator.com/item?id=1', words: 'hi', day: '2025-01-01', points: null },
    { channel: 'x', by: 'a', url: 'https://x.com.evil.com/foo', words: 'hi', day: '2025-01-01', points: null },
    { channel: 'x', by: 'a', url: 'https://x.com\\@evil.com/foo', words: 'hi', day: '2025-01-01', points: null },
    { channel: 'hn', by: 'a', url: 'https://x.com/alice/status/1', words: 'mismatch', day: '2025-01-01', points: null },
    { channel: 'other', by: 'a', url: 'https://x.com/alice/status/1', words: 'unknown ch', day: '2025-01-01', points: null },
    { channel: 'hn', by: 'a', url: 'https://news.ycombinator.com/item?id=1', words: 'future', day: '2099-01-01', points: null },
    { channel: 'hn', by: 'a', url: 'https://news.ycombinator.com/item?id=1', words: 'bad date', day: '2025-02-30', points: null },
    { channel: 'hn', by: 'a', url: 'https://news.ycombinator.com/item?id=1', words: 'bad pts', day: '2025-01-01', points: -5 },
    { channel: 'hn', by: 'a', url: 'https://news.ycombinator.com/item?id=1', words: 'str pts', day: '2025-01-01', points: '10' },
    { channel: 'hn', by: 'a', url: 'https://news.ycombinator.com/item?id=1', words: '   \u202e\u0000  ', day: '2025-01-01', points: null },
    { channel: 'hn', by: 123, url: 'https://news.ycombinator.com/item?id=1', words: 'num by', day: '2025-01-01', points: null }
  ];
  assert.equal(renderSection({ posts: bad }, Date.UTC(2026, 11, 29)), '');
});

test('said: does not follow a redirect and leaves the page unchanged', async () => {
  const { handleRequest } = await loadWorker();
  let targetHits = 0;
  await withServer((req, res) => {
    if (req.url === '/target') {
      targetHits++;
      res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({
        posts: [{ channel: 'hn', by: 'x', url: 'https://news.ycombinator.com/item?id=1', words: 'should not load', day: '2025-01-01', points: null }]
      }));
      return;
    }
    res.writeHead(302, { Location: '/target' }).end();
  }, async (base) => {
    const res = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, {
      saidUrl: `${base}/said/hidden.json`,
      cache: null,
      HTMLRewriter: FakeHTMLRewriter
    });
    assert.equal(targetHits, 0);
    assert.equal(Buffer.compare(Buffer.from(await res.arrayBuffer()), HIDDEN_HTML), 0);
  });
});

test('said: server away, 500 or slow leaves the page unchanged and finishes within the timeout', async () => {
  const { handleRequest } = await loadWorker();
  // Unreachable port: start and immediately close a server to get an unused port.
  const closedPort = await new Promise((resolve) => {
    const s = http.createServer();
    s.listen(0, '127.0.0.1', () => {
      const p = s.address().port;
      s.close(() => resolve(p));
    });
  });
  const away = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, {
    saidUrl: `http://127.0.0.1:${closedPort}/said/hidden.json`,
    cache: null,
    HTMLRewriter: FakeHTMLRewriter,
    timeoutMs: 300
  });
  assert.equal(Buffer.compare(Buffer.from(await away.arrayBuffer()), HIDDEN_HTML), 0);

  // HTTP 500.
  await withServer((req, res) => {
    res.writeHead(500).end('error');
  }, async (base) => {
    const res = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, {
      saidUrl: `${base}/said/hidden.json`,
      cache: null,
      HTMLRewriter: FakeHTMLRewriter
    });
    assert.equal(Buffer.compare(Buffer.from(await res.arrayBuffer()), HIDDEN_HTML), 0);
  });

  // Slow server aborted at timeoutMs.
  let pendingTimer;
  await withServer((req, res) => {
    pendingTimer = setTimeout(() => {
      if (!res.writableEnded) res.writeHead(200).end('{}');
    }, 3000);
    req.on('close', () => clearTimeout(pendingTimer));
  }, async (base) => {
    const t0 = Date.now();
    const res = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, {
      saidUrl: `${base}/said/hidden.json`,
      cache: null,
      HTMLRewriter: FakeHTMLRewriter,
      timeoutMs: 120
    });
    const elapsed = Date.now() - t0;
    clearTimeout(pendingTimer);
    assert.ok(elapsed < 1000, `expected quick abort, took ${elapsed}ms`);
    assert.equal(Buffer.compare(Buffer.from(await res.arrayBuffer()), HIDDEN_HTML), 0);
  });
});

test('said: caches for 5 minutes and skips upstream on non-GET or other paths', async () => {
  const { handleRequest } = await loadWorker();
  let calls = 0;
  const cache = makeCache();
  await withServer((req, res) => {
    calls++;
    res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({
      posts: [{ channel: 'hn', by: 'spiantino', url: 'https://news.ycombinator.com/item?id=1', words: 'Works great', day: '2025-01-30', points: null }]
    }));
  }, async (base) => {
    const opts = { saidUrl: `${base}/said/hidden.json`, cache, HTMLRewriter: FakeHTMLRewriter, now: Date.UTC(2026, 11, 29) };
    // Non-GET and other paths never touch upstream.
    await handleRequest(new Request('https://hidden.console.so/', { method: 'HEAD' }), makeEnv(), null, opts);
    await handleRequest(new Request('https://hidden.console.so/download/'), makeEnv(), null, opts);
    assert.equal(calls, 0);

    // First GET / fetches once and caches with max-age=300.
    const r1 = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, opts);
    assert.match(await r1.text(), /Works great/);
    assert.equal(calls, 1);
    const cached = cache.store.get(`${base}/said/hidden.json`);
    assert.equal(cached.headers.get('cache-control'), 'public, max-age=300');

    // Second GET / uses cache without calling upstream.
    const r2 = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, opts);
    assert.match(await r2.text(), /Works great/);
    assert.equal(calls, 1);
  });
});

test('said: never reads the cache that fetch() fills with the raw feed', async () => {
  const { handleRequest } = await loadWorker();
  const had = globalThis.caches;
  Object.defineProperty(globalThis, 'caches', { configurable: true, writable: true, value: {
    default: { match: async () => new Response('<h1>raw feed</h1>'), put: async () => {} },
    open: async () => makeCache()
  } });
  try {
    const res = await handleRequest(new Request('https://hidden.console.so/'), makeEnv(), null, {
      fetcher: async () => new Response('{"posts":[]}'), HTMLRewriter: FakeHTMLRewriter
    });
    assert.equal(Buffer.compare(Buffer.from(await res.arrayBuffer()), HIDDEN_HTML), 0);
  } finally {
    Object.defineProperty(globalThis, 'caches', { configurable: true, writable: true, value: had });
  }
});

test('said: a page with posts has no ETag of the static file and is never answered with 304', async () => {
  const { handleRequest } = await loadWorker();
  const env = { ASSETS: { fetch: async (r) => (r.headers.get('if-none-match') === '"s"'
    ? new Response(null, { status: 304, headers: { ETag: '"s"' } })
    : new Response(HIDDEN_HTML, { headers: { 'Content-Type': 'text/html', ETag: '"s"' } })) } };
  const get = (posts) => handleRequest(new Request('https://hidden.console.so/', { headers: { 'If-None-Match': '"s"' } }), env, null, {
    cache: null, HTMLRewriter: FakeHTMLRewriter, fetcher: async () => new Response(JSON.stringify({ posts }))
  });
  const res = await get([{ channel: 'x', by: 'a', url: 'https://x.com/a/status/1', words: 'Works great', day: '2025-01-01', points: null }]);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('etag'), null);
  assert.match(await res.text(), /Works great/);
  assert.equal((await get([])).status, 304);
});
