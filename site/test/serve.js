// serve.js: the built website on this machine, with the headers the live site will give it.
//
//   node site/test/serve.js [port]     http://127.0.0.1:8000/
const fs = require("fs"), http = require("http"), path = require("path");

const TYPES = { html: "text/html; charset=utf-8", css: "text/css; charset=utf-8", txt: "text/plain; charset=utf-8", png: "image/png", jpg: "image/jpeg", webp: "image/webp", svg: "image/svg+xml", xml: "application/xml" };

// The rules of a Cloudflare _headers file: every block that fits counts, in order, and a name that is set twice holds both values.
function headersFor(text, address) {
  const set = {};
  let fits = false;
  for (const line of text.split("\n")) {
    if (/^\//.test(line)) { const at = line.trim(); fits = at.endsWith("*") ? address.startsWith(at.slice(0, -1)) : address === at; }
    else if (fits && line.trim()) {
      const [, name, value] = /^\s+([\w-]+): (.*)$/.exec(line), key = name.toLowerCase();
      set[key] = set[key] ? set[key] + ", " + value : value;
    }
  }
  return set;
}

async function serve(out, port) {
  const rules = fs.readFileSync(path.join(out, "_headers"), "utf8");
  const server = http.createServer((q, a) => {
    const address = q.url.replace(/[?#].*/, ""), file = path.join(out, address.endsWith("/") ? address + "index.html" : address);
    if (!file.startsWith(out + path.sep) || path.basename(file).startsWith("_") || !fs.existsSync(file) || fs.statSync(file).isDirectory()) { // as Cloudflare: the page 404.html
      a.writeHead(404, headersFor(rules, address)); return a.end(fs.readFileSync(path.join(out, "404.html")));
    }
    a.writeHead(200, { "content-type": TYPES[path.extname(file).slice(1)] || "application/octet-stream", ...headersFor(rules, address) });
    a.end(fs.readFileSync(file));
  });
  await new Promise((ok) => server.listen(port || 0, "127.0.0.1", ok));
  return { url: `http://127.0.0.1:${server.address().port}`, close: () => server.close() };
}

module.exports = { serve, headersFor };
if (require.main === module) serve(path.join(__dirname, "..", "dist"), +process.argv[2] || 8000).then((s) => console.log(s.url + "/"));
