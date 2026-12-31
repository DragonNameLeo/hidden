#!/usr/bin/env node
// build.js: writes the website, https://hidden.console.so, as a folder of static files. Needs
// node and nothing else.
//
//   node site/build.js      writes site/dist
//
// The words are in pages.js, the look in site.css, the pictures in img/. worker.js puts what people say into the
// home page when Cloudflare serves it.
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const { ORIGIN, NAV, FOOTER, PAGES, APPS, SHARE } = require("./pages.js");

const HOST = new URL(ORIGIN).host;
// The pages run no script, ask no other host, and send their one form to our mail list.
const HEADERS = `/*
  Content-Security-Policy: default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; form-action https://letters.console.so
  X-Content-Type-Options: nosniff
  Referrer-Policy: strict-origin-when-cross-origin
/img/*
  Cache-Control: public, max-age=86400
`;

const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const source = (file) => path.join(__dirname, file);
// A changed picture or stylesheet gets a new address, so nobody keeps the old one.
const marked = (file) => `${file}?v=${crypto.createHash("md5").update(fs.readFileSync(source(file))).digest("hex").slice(0, 8)}`;
const icon = (id) => `<img src="/${marked(`img/${id}.webp`)}" alt="" width="256" height="256">`;

const link = ([text, href], on) => `<a href="${href}"${text === on ? ' class="on" aria-current="page"' : ""}>${text}</a>`;
const header = (on) => `<header class="wrap hd"><a class="brand" href="/">${icon("hidden-bar")}Hidden Bar</a><nav class="nav" aria-label="Site">${NAV.map((l) => link(l, on)).join("")}</nav></header>`;
const footer = () => `<footer class="wrap ft"><nav class="nav" aria-label="Footer">${FOOTER.map((l) => link(l)).join("")}</nav><p class="muted">Made by <a href="https://console.so/">Console Labs</a>.</p></footer>`;

const family = () => `<h2>More small Mac apps</h2>
<ul class="fam">${APPS.map((a) => `<li><a href="${a.site}">${icon(a.id)}<span><b>${esc(a.name)}</b><span>${esc(a.line)}</span></span></a></li>`).join("\n")}</ul>
<p><a href="https://console.so/apps/">All apps</a></p>`;

// The field of our mail list, at the end of the home page. The list knows this site by its host name.
const mailField = () => `<div class="wrap"><form class="card tell" method="post" action="https://letters.console.so/join">
<h2>${icon("hidden-bar")}Liked this? We make a new one often.</h2>
<p>One mail when the next thing is ready. Nothing else.</p>
<input type="hidden" name="site" value="${HOST}">
<div class="tell-hide" aria-hidden="true"><input name="leave_empty" tabindex="-1" autocomplete="off"></div>
<div class="tell-row"><label class="tell-hide" for="tell-mail">Your mail address</label><input id="tell-mail" type="email" name="mail" placeholder="your mail" autocomplete="email" maxlength="254" required><button>Tell me</button></div>
<p class="muted small">We keep only your mail. Leave with one click. <a href="https://letters.console.so/privacy">What we keep</a></p>
</form></div>
`;

// Cloudflare rewrites mail addresses into a script, which these pages do not allow. The comments switch that off.
const mail = (address) => `<!--email_off--><a href="mailto:${address}">${address}</a><!--/email_off-->`;
const shot = ({ file, width, height, alt }, cls) => `<div class="shot${cls ? ` ${cls}` : ""}"><img src="/img/${file}" alt="${esc(alt)}" width="${width}" height="${height}"></div>`;

const share = ({ file, alt }) => `<meta property="og:image" content="${ORIGIN}/${marked(`img/${file}`)}">
<meta property="og:image:width" content="2400">
<meta property="og:image:height" content="1260">
<meta property="og:image:alt" content="${esc(alt)}">
<meta name="twitter:card" content="summary_large_image">`;

function page(p) {
  const url = `${ORIGIN}/${p.path.replace(/\.html$/, "")}`;
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(p.title)}</title>
<meta name="description" content="${esc(p.description)}">${p.noindex ? '\n<meta name="robots" content="noindex">' : ""}
<link rel="canonical" href="${url}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Hidden Bar">
<meta property="og:title" content="${esc(p.title)}">
<meta property="og:description" content="${esc(p.description)}">
<meta property="og:url" content="${url}">
${share(SHARE)}
<link rel="icon" href="/img/favicon.png" type="image/png">
<link rel="stylesheet" href="/${marked("site.css")}">
</head>
<body class="s">
${header(p.nav)}
<main class="wrap">${p.body({ icon: icon("hidden-bar"), family: family(), mail, shot })}</main>
${p.path ? "" : mailField()}${footer()}
</body>
</html>
`;
}

function build(out) {
  fs.rmSync(out, { recursive: true, force: true });
  const write = (file, text) => { fs.mkdirSync(path.dirname(path.join(out, file)), { recursive: true }); fs.writeFileSync(path.join(out, file), text); };

  write("_headers", HEADERS);
  for (const p of PAGES) write(p.path.endsWith(".html") ? p.path : `${p.path}index.html`, page(p));
  write("site.css", fs.readFileSync(source("site.css")));
  fs.cpSync(source("img"), path.join(out, "img"), { recursive: true, filter: (f) => !f.endsWith(".DS_Store") });
  // Cloudflare runs the worker for the home page only. Neither file is served.
  write("_worker.js", fs.readFileSync(source("worker.js")));
  write("_routes.json", `${JSON.stringify({ version: 1, include: ["/"], exclude: [] })}\n`);
  const urls = PAGES.filter((p) => !p.noindex).map((p) => `<url><loc>${ORIGIN}/${p.path}</loc></url>`);
  write("sitemap.xml", `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls.join("\n")}\n</urlset>\n`);
  write("robots.txt", `User-agent: *\nAllow: /\n\nSitemap: ${ORIGIN}/sitemap.xml\n`);
}

module.exports = { build };

if (require.main === module) {
  const out = path.join(__dirname, "dist");
  build(out);
  console.log(`site: ${out}`);
}
