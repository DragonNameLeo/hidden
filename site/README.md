# The website

The pages of [hidden.console.so](https://hidden.console.so): home, `/download/`, `/support/`, `/contribute/`, `/privacy/` and the page for a wrong address.

**Nothing is served from here yet.** Until the move is done, the live site comes from another place, and a change here does not show there. The deploy below is ready and has not run. A maintainer says when that changes.

```
 pages.js   the words ────┐
 site.css   the look      ├──► build.js ──► site/dist/   the whole site, ready to serve
 img/       the pictures  │                   _headers   the headers, for Cloudflare Pages
 worker.js  the posts ────┘                   _worker.js, _routes.json   the posts, for the home page only
```

## Build and look

```bash
node site/build.js              # writes site/dist, which git ignores
node site/test/serve.js 8000    # http://127.0.0.1:8000/, with the headers of the live site
node site/test/build-test.js    # the workflow "Website" runs both for a pull request that changes the site
node --test site/test/said-test.js
```

The build needs node and nothing else.

## Deploy

A maintainer starts it, from `develop` only. A merge deploys nothing.

```bash
gh workflow run site-deploy.yml --ref develop
```

`.github/workflows/site-deploy.yml` tests and builds the site, uploads it to the Cloudflare Pages project `hidden-bar`, makes sure that this version went live, then runs `site/check.js`: every address and its headers have to be what this build says. The project calls its live branch `main`, so the upload says `--branch main`: that is a name at Cloudflare, and this repo has no such branch. Cloudflare switches to a new version in one step when the upload is complete, so a failed upload leaves the live pages as they are. The key is in the GitHub environment `production`, which only `develop` can use, and it can edit Pages and nothing else.

To look at a build before that, a maintainer uploads it by hand with `--branch <any name but main>`. That makes a preview at `https://<name>.hidden-bar.pages.dev`, which tells search engines to stay away. `node site/check.js <its address>` checks it the same way.

`site/deploy/` holds the version of Wrangler and a lockfile for all it brings: that code runs next to the key. For a newer one, change the version in `package.json`, run `npm install --prefix site/deploy --package-lock-only --ignore-scripts`, read what changed, and upload a preview with it first.

### What people say

The home page can show posts about Hidden Bar, from `https://go.console.so/said/hidden.json`. `worker.js` asks for them at most every 5 minutes, waits at most 2 seconds, follows no redirect, and puts them after the list "What it does". When the answer is missing, slow, wrong or empty, visitors get the page as it was built. `_routes.json` sends only `/` through the worker. `check.js` leaves that one part out when it compares the page.

### The way back

Read the summary of the run first. It says what is live.

| The run says | What to do |
|---|---|
| "nothing went live" | Nothing to take back. The live pages are the ones from before |
| "Live now", and "Check every live address" or "Upload" is red | The new version is live. Read what is wrong with it, and go back if visitors suffer from it |
| "something else deployed too" | Find out who, before you do more |
| "Cloudflare did not say what is live", or none of these | Look in Cloudflare whether the newest production deployment has the commit this run built, the newest on `develop` at its start. If not, nothing went live |

Going back takes seconds and needs no build:

1. Take the version from "Live before this run". After several bad runs in a row, take it from the first of them: the later ones name a bad version.
2. Cloudflare dashboard, Workers & Pages, `hidden-bar`, Deployments. Find that version in the list of production deployments: its name is the first part of the address. Do not go by the place in the list.
3. Open its menu and choose "Rollback to this deployment".
4. Look at `/`, `/download/`, `/support/` and `/privacy/`.

Cloudflare keeps the last 100 deployments, and a preview cannot be a target. Then fix `develop` and deploy again: the next deploy replaces the version you went back to.

## What to know before a change

- The README, other sites and people hold links to the addresses. `test/build-test.js` lists them and fails when one is missing.
- The pages name documents of this repo, such as `SECURITY.md`. The test fails when one is gone, so change the page in the same pull request.
- The pages have no script, no inline style and load nothing from another host. The policy in `build.js` enforces it.
- Write a mail address with `mail()`: Cloudflare turns a bare one into a script, and the policy blocks it.
- The mail field at the end of the home page posts to our mail list, which knows this site by its host name. Keep the names of its fields.
- The pages describe the version people can download, so new words go live with the release, not before.
- The music of the App Store video asks for the credit on `/support/`. Keep it as long as the video is there.
- `site.css` is the sheet of all websites of our small Mac apps, taken over on 2026-12-31. Some rules in it draw pictures of the other apps.
