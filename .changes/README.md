# Changelog fragments

Feature and fix PRs never edit `CHANGELOG.md`. Parallel PRs that each add a line under `## [Unreleased]` conflict with each other, and each merge puts every other open PR behind. A PR adds its own small file here instead.

## Add a fragment (optional)

- One file per PR: `.changes/<issue-or-slug>.md`, for example `.changes/312-sign-in-timeout.md`.
- One short bullet per line, each starting with a lowercase tag and a colon, the same tags `CHANGELOG.md` uses: `- app: ...`, `- cli: ...`, `- security: ...`. `- dev:` lines (tooling, CI, tests) stay out of the release notes.
- A fragment is optional. Add one when users should read about the change. When a product path (`product_paths` in `kit.toml`) changes with no fragment, `pr-shape` prints a note, not a failure.

```markdown
- app: sign-in waits 30 seconds before it times out.
```

A PR that already edited `CHANGELOG.md` drops the edit by restoring the merge-base copy, then moves its line into a fragment:

```bash
git checkout "$(git merge-base origin/main HEAD)" -- CHANGELOG.md
```

Never restore the newer `origin/main` copy: it still differs from the merge base, so `pr-shape` counts it as an edit.

`pr-shape` (check 7, note-each-change and build-release-notes) refuses a direct `CHANGELOG.md` edit on a non-release PR and an untagged line in a fragment.

## At release time

1. Preview the notes: `bash scripts/release-notes.sh Unreleased` prints the fragments, in file name order, ahead of any entries already under `## [Unreleased]`.
2. Fold the fragments into `CHANGELOG.md` under the new `## [<version>] - YYYY-MM-DD` heading. This lists them: `find .changes -maxdepth 1 -name '*.md' ! -name README.md | LC_ALL=C sort | xargs cat`.
3. Delete the folded fragment files in the same release commit. Keep this `README.md`.
4. Open the release PR with a title such as `chore(release): cut the next version`. Only a release PR may edit `CHANGELOG.md`: its title starts `release:`, `chore(release):` or `chore: release`, its diff adds a versioned `## [<version>]` heading, or its body has a line `changelog-release-ok: <reason, 10+ characters>`.
