# Verification: a fresh clone gets the missing agent files warning

`repokit sync` moves the harness from v0.12.2 to v0.12.3. The new `scripts/doctor.sh` warns when a clone has no local agent files and names the command that writes them.

The check makes a throwaway clone and runs the doctor with `PATH=/usr/bin:/bin`, so repokit is not found. Nothing from Hidden Bar was built or launched.

## Check script (fresh-clone-warns.sh)

Run from the repo root.

```bash
#!/usr/bin/env bash
# A fresh clone with no repokit on PATH must get the missing-agent-files warning.
set -euo pipefail
d="$(mktemp -d /tmp/fresh-clone.XXXXXX)"
git clone -q --template= . "$d/repo"
cp -f scripts/doctor.sh "$d/repo/scripts/doctor.sh"
out="$(cd "$d/repo" && env PATH=/usr/bin:/bin bash scripts/doctor.sh || true)"
trash "${d:?}"
grep -A1 '^warn' <<<"$out" || { echo "no warning about the local agent files"; exit 1; }
```

## Green run

Command: bash fresh-clone-warns.sh
Exit: 0
Output:
```
warn  the local agent files (skills, command guard, Gemini settings) are absent: git does not carry them
      Fix: brew install consolelabs/tap/repokit && repokit sync
```
Verdict: PASS

## Negative control

Run with `bash scripts/negative-control.sh "bash fresh-clone-warns.sh" "git show origin/HEAD:scripts/doctor.sh > scripts/doctor.sh"`. The break puts the v0.12.2 doctor back.

Command: bash fresh-clone-warns.sh
Exit: 1
Output:
```
no warning about the local agent files
```
Verdict: RED, as expected

Restored with git checkout. The tree was clean and the check exited 0 again.
