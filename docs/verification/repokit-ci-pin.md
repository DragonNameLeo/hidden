# Repokit CI pin 0.12.1

Both repokit workflows pin repokit 0.12.1. The pinned binary must load this repo's `kit.toml`, which has the keys `agent_files` and `changelog_dir`.

The check ran on macOS arm64. It builds and launches nothing from Hidden Bar.

## Check script (check-pin.sh)

Run from the repo root.

```bash
#!/usr/bin/env bash
# For each repokit workflow: download the pinned darwin arm64 release, match its
# checksum to the pin, then run it against this repo.
set -euo pipefail
for wf in repokit repokit-docs; do
    file=".github/workflows/$wf.yml"
    v="$(sed -n 's/^ *REPOKIT_VERSION: "\(.*\)"$/\1/p' "$file")"
    sum="$(sed -n 's/^ *REPOKIT_SHA256_DARWIN_ARM64: "sha256:\([0-9a-f]*\)".*/\1/p' "$file")"
    d="$(mktemp -d /tmp/repokit-pin.XXXXXX)"
    curl -sfL -o "$d/r.tgz" "https://github.com/consolelabs/releases/releases/download/repokit-v$v/repokit_${v}_darwin_arm64.tar.gz"
    echo "$sum  $d/r.tgz" | shasum -a 256 -c - >/dev/null
    tar -xzf "$d/r.tgz" -C "$d"
    echo "$wf.yml pins $v, checksum OK"
    out="$("$d/repokit" check 2>&1)" || { echo "$out"; exit 1; }
    echo "$out" | grep -E '^Controls:'
done
```

## Green run

Command: bash check-pin.sh
Exit: 0
Output:
```
repokit.yml pins 0.12.1, checksum OK
Controls: 33 of 33 pass (profile public-app)
repokit-docs.yml pins 0.12.1, checksum OK
Controls: 33 of 33 pass (profile public-app)
```

Verdict: PASS

## Negative control

Run with `bash scripts/negative-control.sh "bash check-pin.sh" "<restore both workflows from d271195>"`. The break puts the old 0.11.0 pins back.

Command: bash check-pin.sh
Exit: 1
Output:
```
repokit.yml pins 0.11.0, checksum OK
repokit: kit.toml: unknown key repo.agent_files, repo.changelog_dir
See https://github.com/consolelabs/repokit/blob/main/docs/manual/troubleshooting.md#config-invalid
```

Verdict: RED, as expected

After the restore the tree was clean and the check exited 0 again.
