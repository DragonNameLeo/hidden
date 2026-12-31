#!/usr/bin/env node
// live.js: which version of the website is live at Cloudflare. Reads only. For site-deploy.yml.
//
//   node site/deploy/live.js                      names it, for the way back
//   node site/deploy/live.js <version> <commit>   fails unless a newer one than <version>, made from <commit>, is live
//
// The second one is there because Wrangler can end with exit 0 although its upload failed.
// Needs CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID. Prints neither.
const fs = require("fs");
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const nameOf = (live) => live.id.slice(0, 8);
// What stands against the new version being live, or nothing.
function against(live, before, commit) {
  if (nameOf(live) === before) return `nothing went live: ${before} is still the live version, so there is nothing to take back`;
  const from = live.deployment_trigger?.metadata?.commit_hash || "none";
  return from === commit ? "" : `${nameOf(live)} is live, made from commit ${from.slice(0, 8)} and not from ${commit.slice(0, 8)}: something else deployed too`;
}

// Why there is no answer, in words of our own: the text of an error can hold the key.
const reason = (e) => (Number.isInteger(e.status) ? `status ${e.status}` : e.name === "TimeoutError" ? "too slow" : "no answer");

// Asks until the answer is right, a limited number of times. A lost answer is asked again like a
// wrong one: it says nothing about the version, which may well be live.
async function settle(ask, judge, { tries = 6, pause = 5000 } = {}) {
  let live, wrong;
  for (let i = 0; i < tries; i++) {
    if (i) await wait(pause);
    try { live = await ask(); wrong = judge(live); } catch (e) { wrong = `Cloudflare did not say what is live (${reason(e)})`; }
    if (!wrong) break;
  }
  return { live, wrong };
}

async function liveVersion() {
  const { CLOUDFLARE_API_TOKEN: key, CLOUDFLARE_ACCOUNT_ID: account } = process.env;
  const answer = await fetch(`https://api.cloudflare.com/client/v4/accounts/${account}/pages/projects/hidden-bar`, { headers: { Authorization: `Bearer ${key}` }, signal: AbortSignal.timeout(15000) });
  const live = (await answer.json().catch(() => ({}))).result?.canonical_deployment;
  if (!live) throw Object.assign(new Error(), { status: answer.status });
  return live;
}

module.exports = { against, settle, liveVersion };

if (require.main === module) (async () => {
  const [before, commit] = process.argv.slice(2);
  const tell = (line) => { console.log(line); if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, line + "\n\n"); };
  if (!before) {
    const { live, wrong } = await settle(liveVersion, () => "");
    if (wrong) { console.error("live.js: " + wrong); process.exit(1); }
    const name = nameOf(live);
    tell(`Live before this run: ${name}. The way back leads to this version: https://${name}.hidden-bar.pages.dev`);
    if (process.env.GITHUB_OUTPUT) fs.appendFileSync(process.env.GITHUB_OUTPUT, `before=${name}\n`);
    return;
  }
  if (!commit) { console.error("usage: live.js [<version> <commit>]"); process.exit(2); }
  const { live, wrong } = await settle(liveVersion, (v) => against(v, before, commit));
  if (!wrong) return tell(`Live now: ${nameOf(live)}, made from ${commit.slice(0, 8)}`);
  tell("FAIL: " + wrong);
  process.exit(1);
})().catch((e) => { console.error("live.js: failed, " + reason(e)); process.exit(1); });
