#!/usr/bin/env node
// check.js: is what a server sends the build of this folder? Asks for every file of site/dist and
// compares its content and headers. GET only. Run node site/build.js first, from the same commit.
//
//   node site/check.js https://hidden.console.so
//   node site/check.js https://<branch>.hidden-bar.pages.dev     a preview: it must say noindex
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const { headersFor } = require("./test/serve.js");

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
// Cloudflare takes these comments out of a page when it serves it.
const plain = (file, bytes) => (file.endsWith(".html") ? Buffer.from(String(bytes).replace(/<!--\/?email_off-->/g, "")) : bytes);
// worker.js puts this part into the home page when there are posts. The rest of the page has to be the build.
const SAID = /(<ul class="feat">[\s\S]*?<\/ul>)\n<h2>What people say<\/h2>\n<ul class="said">[\s\S]*?<\/ul>/;
const SAFETY = ["content-security-policy", "x-content-type-options", "referrer-policy"];

// What is wrong with one address, or nothing.
async function wrongWith(origin, file, dist, rules, preview) {
  // Cloudflare reads _worker.js and _routes.json and serves neither, so they answer like an address that is not there.
  const nothing = file === null || file.startsWith("_");
  const address = file === null ? "/no-such-page" : `/${file.replace(/index\.html$/, "")}`, shown = nothing ? "404.html" : file;
  // An address nobody asked for yet, so that no cache answers with an older version.
  const answer = await fetch(`${origin}${address}?check=${crypto.randomUUID()}`, { signal: AbortSignal.timeout(15000) }).catch((e) => e);
  if (answer instanceof Error) return [`${address}: no answer (${answer.cause?.code || answer.name})`];
  let body = Buffer.from(await answer.arrayBuffer().catch(() => ""));
  if (file === "index.html") body = Buffer.from(String(body).replace(SAID, "$1"));
  const wrong = [];
  const want = headersFor(rules, address), got = (name) => answer.headers.get(name) || "";
  if (answer.status !== (nothing ? 404 : 200)) wrong.push(`status ${answer.status}`);
  if (!plain(shown, body).equals(plain(shown, fs.readFileSync(path.join(dist, shown))))) wrong.push("another content");
  for (const name of SAFETY) if (got(name) !== (want[name] || "")) wrong.push(`${name} is "${got(name)}"`);
  if (want["cache-control"] && got("cache-control") !== want["cache-control"]) wrong.push(`cache-control is "${got("cache-control")}"`);
  // Cloudflare says noindex on every page of a preview. A 404 is in no index, so it goes without.
  if (!nothing && /noindex/.test(got("x-robots-tag")) !== preview) wrong.push(preview ? "a preview without noindex" : "noindex on the live site");
  return wrong.map((w) => `${address}: ${w}`);
}

// A new version takes some seconds to reach every server of Cloudflare, so what is wrong is asked again.
async function checkSite(origin, dist, { tries = 6, pause = 10000 } = {}) {
  const rules = fs.readFileSync(path.join(dist, "_headers"), "utf8"), preview = new URL(origin).host.endsWith(".hidden-bar.pages.dev");
  const files = fs.readdirSync(dist, { recursive: true }).filter((f) => f !== "_headers" && fs.statSync(path.join(dist, f)).isFile());
  let left = [...files, null], wrong = [];
  for (let i = 0; left.length && i < tries; i++) {
    if (i) await wait(pause);
    const again = [];
    wrong = [];
    for (let at = 0; at < left.length; at += 8) {
      const part = left.slice(at, at + 8), found = await Promise.all(part.map((f) => wrongWith(origin, f, dist, rules, preview)));
      found.forEach((w, k) => { if (w.length) { again.push(part[k]); wrong.push(...w); } });
    }
    left = again;
  }
  return { asked: files.length + 1, wrong };
}

module.exports = { checkSite };

if (require.main === module) {
  if (!process.argv[2]) { console.error("usage: node site/check.js <address of the site>"); process.exit(2); }
  const origin = new URL(process.argv[2]).origin;
  checkSite(origin, path.join(__dirname, "dist")).then(({ asked, wrong }) => {
    for (const w of wrong) console.log("FAIL  " + w);
    console.log(wrong.length ? `${origin}: ${wrong.length} wrong, ${asked} addresses asked` : `${origin}: all ${asked} addresses are right`);
    process.exit(wrong.length ? 1 : 0);
  });
}
