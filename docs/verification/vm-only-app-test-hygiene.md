# Verification: app-hosted HiddenTests never run on a live desktop host

`scripts/test.sh` now needs one of three things before it calls `xcodebuild`: `CI=true` (GitHub Actions), `--unit-only` (HiddenBarTests only, no app host), or an explicit app-host opt-in (`--allow-app-host` or `HIDDEN_ALLOW_APP_HOST_TESTS=1`, for a Lume VM). Anything else exits 2 with a message. `HiddenTests` has `TEST_HOST` set to `Hidden Bar.app`; `HiddenBarTests` has none. Every `xcodebuild` call in these runs used a stub or ran `HiddenBarTests` only. `HiddenTests` and `Hidden Bar.app` were never started by these checks (the live copy under `/Applications` was already running before and kept the same pid).

## Negative control: guard removed, the check goes red

The check puts a stub `xcodebuild` first on `PATH`, runs `scripts/test.sh` with `CI` unset and no flag, and passes only on exit 2 with zero `xcodebuild` calls. `scripts/negctl.sh` disables the guard line, expects red, restores, expects green.

```
Command: bash scripts/negctl.sh "bash /tmp/guard-check.sh" "sed -i.bak 's/if \[ \"${CI:-}\" != true \] \&\&/if false \&\&/' scripts/test.sh"
Exit: 1
Output:
guard exit=1 xcodebuild_calls=4
Verdict: RED, as expected
```

negctl restored `scripts/test.sh`, re-ran the check green (`guard exit=2 xcodebuild_calls=0`), and left the tree clean. This is the negative control.

## Fail closed on the live host (no flag, no CI)

```
Command: bash scripts/test.sh
Exit: 2
Output:
scripts/test.sh: refusing to run. This would run the app-hosted HiddenTests, which launch
"Hidden Bar.app" on this desktop (second menu bar app, permission dialogs).
  - On a live Mac host run only the non-app-hosted unit tests:  scripts/test.sh --unit-only
  - For app-hosted HiddenTests, run inside a Lume VM (hb-macos2721 or hb-macos274):
      scripts/test.sh --allow-app-host
  - Or push and let GitHub CI run them (CI=true).
Verdict: PASS
```

No `Hidden Bar` process other than the pre-existing live pid appeared, and no result directory was created.

## Green run: --unit-only, both schemes, no app host

```
Command: bash scripts/test.sh --unit-only
Exit: 0
Output:
selection: --unit-only: HiddenBarTests (no app host)   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   19.9     11.3     31.2     630       0  ok
Hidden Bar App Store         18.2      9.7     27.9     638       0  ok
wall clock                                     31.4
Verdict: PASS
```

The Direct result bundle lists one test bundle, `HiddenBarTests`. After the run `pgrep` showed only the pre-existing live pid.

## Mode matrix (stub xcodebuild, nothing real runs)

| Invocation | Exit | xcodebuild calls | `-only-testing` |
|---|---|---|---|
| `CI=true scripts/test.sh --scheme direct` (CI path, as `ci.yml` runs it) | stub rc | 2 (build, test) | none (full suite) |
| no `CI`, no flag | 2 | 0 | n/a |
| `HIDDEN_ALLOW_APP_HOST_TESTS=1 --scheme appstore` | stub rc | 2 | none |
| `--allow-app-host --scheme direct` | stub rc | 2 | none |
| `--unit-only --scheme direct` | stub rc | 2 | `HiddenBarTests` |
| `--unit-only --scheme appstore` | stub rc | 2 | `HiddenBarTests` |
| `--unit-only` (both schemes) | stub rc | 4 | `HiddenBarTests` |
| `--unit-only --changed` (HiddenTests selectors dropped) | stub rc | 4 | `HiddenBarTests` |
| `--unit-only --allow-app-host` | 2 | 0 | n/a |

"stub rc" is 1 because the stub writes no result bundle; the point is the call shape.

## Static checks and CI path

```
Command: bash -n scripts/test.sh && shellcheck scripts/test.sh
Exit: 0
Output:
syntax ok; shellcheck printed nothing
Verdict: PASS
```

`.github/workflows/ci.yml` runs `scripts/test.sh --scheme ${{ matrix.key }}` on `xcode-27`; GitHub Actions sets `CI=true`, so the guard passes and the full suite runs unchanged.
