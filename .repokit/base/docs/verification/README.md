# Verification: how to write a proof

A proof is a file that shows a change works. Anyone can read it, run its commands and get the same result. This page has everything you need to write one.

This file is shared with sibling devkits (`devkit`) and doubles as the verification marker when both tools run side by side: `repokit init` never overwrites an existing `docs/verification/README.md`.

## One file per PR

- Write `docs/verification/<slug>.md`. The slug is the branch name without the type, for example `login-timeout`.
- One file per PR, so two PRs never conflict on a proof. Do not edit another PR's file: proofs are dated evidence.
- A change to any file that is not documentation needs one (prove-each-change). CI job `pr-checks` fails the PR without it.
- This README is never a proof. Editing it does not count.
- Keep no hand-edited index or proof counts in `docs/verification/` (`INDEX.md`, `index.md`, `MATERIAL-INDEX.md`). Generate an index on demand with `bash scripts/proof-index.sh` instead; `pr-shape` refuses hand-edited proof index files unless the PR body carries `proof-index-ok: <reason, 10+ characters>`.
- A change with no behavior effect (a comment, a rename, formatting) puts one line in the PR body: `no-proof: <reason, 10+ characters>`. CI prints the reason and skips the proof check.

## The block shape

Every claim is one block. Run the command yourself and paste what it printed.

```
Command: bash scripts/check.sh
Exit: 0
Output:
ok    title is a conventional commit subject
ok    proof: docs/verification/login-timeout.md has Exit, Output, Verdict: RED and a negative control
pr-shape: 0 failed
Verdict: PASS
```

- Command: the exact command, from the repo root.
- Exit: the real exit code.
- Output: real output. Trim to the lines that matter and say how many you cut. Never write "should work" or invent a line.
- Verdict: PASS, or `RED, as expected` for a negative control. A devkit-style negative control block that ends `Verdict: PASS` is also accepted when the same block records a line-start non-zero `Exit:` line (for example `Exit: 1`).

CI reads the file, not only its name. At least one proof file in the PR must hold:

1. an `Exit:` line;
2. an `Output:` line with a non-empty line right after it;
3. a line that starts `Verdict: RED`, or a line that starts `Verdict: PASS` whose block records a line-start non-zero `Exit:` line (a bare `Verdict: PASS` with `Exit: 0` fails);
4. the words "negative control" (any case).

A missing part fails `pr-shape`, and the message names it. A file that has the labels and no real run is not a proof, and a reader will see that.

## What goes in the file

1. A title, `# Verification: <what changed>`, and one paragraph on what the PR does.
2. A green run: one block for each test, build or check that covers the change. Include `bash scripts/check.sh` run on the branch.
3. A negative control (next section).
4. "Not proven": what you did not run or could not run.
5. "Rollback", only for a stateful change.

## The negative control

A green run alone proves little: a test that cannot fail proves nothing. Show that the test goes red when the change is broken (show-the-test-can-fail).

1. Commit the work first. The restore step below only brings back committed text.
2. Break one thing the change adds: remove a check, flip a condition, drop a line.
3. Run the test that should catch it. Paste the block with the failure lines and `Verdict: RED, as expected`.
4. Restore the file: `git checkout -- <file>`.
5. Run the test again. Paste the green block.

Name the one thing you broke. If the test stays green, the test is too weak: fix the test, then repeat.

`scripts/negative-control.sh` runs these steps for you and prints the block. Give it the test command and a command that breaks one thing:

```sh
bash scripts/negative-control.sh "bash scripts/test-login.sh" "sed -i.bak 's/>= 8/>= 0/' src/login.sh"
```

It refuses a tree with uncommitted changes to tracked files, wants green before and red under the break, restores the files the break changed, and wants green again. It exits 0 only for green, red, green. Paste the block it prints. Pass `--timeout <seconds>` when a broken control might hang.

- An absence check (for example secret scanning, leak scanning, or forbidden-marker checks) must also prove against a planted positive control so a broken search cannot falsely pass.
- Any wrapper script that runs another test tool must exit non-zero when the captured log holds a failure, even if the wrapped tool exited 0.
- For code that keeps state across runs or reads structured input, test two runs with different settings and one malformed input.

## Pictures and videos

A picture that stays in the tree makes each checkout slower for good. So it is on the pull request branch for a short time only (show-screen-changes):

1. Take it at the capture place: `capture_place` under `[docs.proof]` in `kit.toml`, a virtual machine, a remote Mac or the cloud. When none is set, say so in the PR.
2. Commit it under `docs/verification/<slug>/` and push.
3. Run `repokit proof links docs/verification/<slug>` and paste the links in the PR body. Each link names the commit.
4. Remove the files in a later commit, before you mark the PR ready. Do not rebase or force-push after step 3.

After a squash merge the default branch never holds the files. The links still open for a person who can read the repo, because GitHub keeps the commits of a pull request.

A repo that merges with merge commits keeps the removed files in history. Squash that one PR. When squash is off, commit the files on a draft pull request of their own, take the links there, and close it without a merge.

`pr-shape` warns when a PR leaves more than 1 MB of pictures and videos in the proof folders. `[docs.proof]` in `kit.toml` changes that: `mode = "block"` refuses a ready PR, `max_mb` is the limit, `folders` are the proof folders, and `allow` names what may stay, such as golden test pictures.

## Verdict rule and round limit

Before starting the first verification run, write down:

1. **Verdict rule:** what counts as `FAIL` (a broken invariant, a regression, or a failing test).
2. **Edge handling:** unrelated edge cases found during verification go into follow-up issues instead of expanding the loop indefinitely.
3. **Round limit:** the maximum automated fix/review rounds before stopping for a human decision (default 3 rounds).

Run the full-suite verification step alone on the machine without parallel builds competing for disk, CPU, or locks.

## Flaky tests and timing bounds

Do not wrap an unexplained failure in "run three times" retries or retry an assertion silently:

- Retry only a step that fails for a documented cause, with a fixed retry cap and a clear log line on every retry; remove the repeat rule once the root cause is fixed.
- Timing bounds warn on shared or virtual runners and fail strictly only when hardware timing is explicitly enabled (for example `REPOKIT_STRICT_TIMING=1`).

## Not proven

List what the proof does not show, in plain words: a device you did not have, a job on the CI runner that you only ran locally, a path that needs a credential you do not have. A short honest list is better than a long claim.

## Real-target smoke check

Features or scripts that read or drive external binaries, OS UIs, or live services must not rely solely on synthetic fixtures or mocks (test-on-the-real-thing). This rule is opt-in: repos and PRs without external-target surfaces pass cleanly with zero noise.

When a change touches an external target, opt in by adding `External target: <surface>` (for example `External target: external binary (shellcheck)`, `External target: OS UI`, or `External target: live service`) to the proof file, adding a `## Real-target smoke check` heading to the proof file, or adding `external-target: <surface>` to the PR body.

Once declared, the proof file must include one of:

1. A real-target smoke check naming the actual target on a `Real target: <name>` line next to a real command block (`Command:`, `Exit:`, `Output:`, `Verdict:`). Synthetic placeholders (`mock`, `fixture`, `synthetic`, `fake`, `stub`, `none`, `tbd`) do not satisfy the check.
2. An explicit explanation under `## Not proven` (or `Not proven: <reason>`, 10+ characters) that names the real target or declared surface and states why it was unavailable in this environment (an unrelated boilerplate `Not proven` note does not satisfy `test-on-the-real-thing`).

## Rollback

For a stateful change (a deploy, data, a migration, a secret), add a "Rollback" section: the command that undoes it, what it leaves behind, and whether you ran it. An irreversible change is a one-way door and needs a second person's yes in the PR.
