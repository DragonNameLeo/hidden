# Repokit 0.12.1 in the PR checks

Claim: with the new pin the doc check reads `kit.toml`, so PRs can pass again.

Command: repokit 0.11.0 (the old pin), `doc-check --changed` on PR 661
Exit: 2
Output:

```
repokit: doc-check: kit.toml: unknown key repo.agent_files, repo.changelog_dir
See https://github.com/consolelabs/repokit/blob/main/docs/manual/troubleshooting.md#doc-check-config
```

Verdict: RED, as expected. This is the negative control.

Command: repokit 0.12.1 (the new pin), the same check
Exit: 0
Output:

```
doc-check: 0 blocking, 0 warnings (0 refs, 0 anchors, 0 targets)
```

Verdict: PASS

The four checksums equal the `SHA256SUMS` file of the release:

```
in the workflow: repokit_0.12.1_darwin_arm64.tar.gz
in the workflow: repokit_0.12.1_darwin_amd64.tar.gz
in the workflow: repokit_0.12.1_linux_amd64.tar.gz
in the workflow: repokit_0.12.1_linux_arm64.tar.gz
```

Limit: the PR checks run from the base branch, so the PR that brings this pin still runs the old one.

Rollback: revert the commit.
