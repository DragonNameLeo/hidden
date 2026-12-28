# Verification: Repokit 0.24.0 with short files

The scripts and git hooks of Repokit in `scripts/` and `.githooks/` are short files now. They run the released Repokit 0.24.0 through `.repokit/run`, which holds one exact version and its checksums. `repokit.yml` and `repokit-docs.yml` call the shared actions in [consolelabs/releases](https://github.com/consolelabs/releases/tree/main/repokit), pinned to one commit. No file of the app, its tests or its release scripts changed.

## Green run

```
Command: bash scripts/check.sh
Exit: 0
Output:
owners: 56 paths, all have a row
pr-shape: 0 failed
passed checks: 40  failed checks: 0
check: all clear
Command: repokit check
Exit: 0
Output:
Your repo is 35 of 35 ready
Command: .repokit/run --or-stop version, a machine with an empty cache
Exit: 0
Output:
repokit v0.24.0
Verdict: PASS
```

The commit before and this one gave the same exit codes in two fresh clones:

| Case | On `develop`, before and after | On a branch, before and after |
|---|---|---|
| Agent guard: push to `main` or `master` | 2, 2 | 2, 2 |
| Agent guard: merge with the GitHub command | 2, 2 | 2, 2 |
| Agent guard: push to `develop` | 0, 0 | 0, 0 |
| Agent guard: push of the own branch | 0, 0 | 0, 0 |
| Agent guard: `git status` | 0, 0 | 0, 0 |
| Git hook: commit | 1, 1 | 0, 0 |

The agent guard did not know `develop` before and does not know it now. The git hook and the branch protection on GitHub stop that push.

The owners table, the secret scan, the private data scan and the proof index ended with 0 before and after. A wrong title ended with 2 before and after. The release notes of 1.14.0 are the same, byte for byte.

## A pull request from a fork

| | Before | After |
|---|---|---|
| `runs-on` of `repokit.yml` and `repokit-docs.yml` | `ubuntu-24.04`, a machine of GitHub | the same |
| Rights of `repokit.yml` | `contents: read` | the same |
| Rights of `repokit-docs.yml`, never started by a pull request | `contents: write`, `pull-requests: write` | the same |
| Secrets named in a workflow | none | none |
| Files of the pull request | read as data, never run | the same |

`ci.yml` and `pr-proof.yml` did not change. The new `pr-checks` ran on the head of the four open pull requests from forks, on a local copy with the event of each one. The old and the new check gave the same result for all four:

```
Command: sh base/.repokit/run --or-stop ci pr-checks, with the event of a fork
Exit: 0
Output:
ok    Title, proof and board link
ok    Docs that fell behind
ok    Owners of scripts and workflows
ok    Secrets
ok    Private data
Verdict: PASS
```

## Negative control

Broke, one at a time: the row of `repokit.yml` taken out of `docs/team/OWNERS.md`, and a machine with no Repokit and no network.

```
Command: bash scripts/check-owners.sh
Exit: 1
Output:
  no owner row: .github/workflows/repokit.yml
Command: bash scripts/pr-shape.sh, no Repokit and no network
Exit: 2
Output:
repokit: no engine: 0.24.0 is not on this machine, and no copy with the right checksum could be downloaded.
repokit: stopped: nothing was checked. Fix: go online and run .repokit/run --or-stop version
Verdict: RED, as expected
```

## Not proven

The short `repokit.yml` judges the first pull request after this one, because `pr-checks` always runs the file of the default branch. The app was not built or started for this change; CI builds and tests it.
