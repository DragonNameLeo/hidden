---
name: live-host-test-boundary
description: App-hosted HiddenTests launch a second Hidden Bar.app on the live desktop; live hosts run scripts/test.sh --unit-only, HiddenTests run only in a Lume VM or CI.
---

`HiddenTests` has `TEST_HOST` set to `Hidden Bar.app`, so any `xcodebuild test` that selects it starts a second copy of the app on the desktop of whoever ran it (extra menu bar item, permission dialogs, shared real `UserDefaults`). `HiddenBarTests` has no host and is safe.

- Live Mac host: `scripts/test.sh --unit-only` (HiddenBarTests only, both schemes, never launches the app).
- App-hosted `HiddenTests` and UI/VNC checks: inside a Lume VM (`hb-macos2721` or `hb-macos274`) with `scripts/test.sh --allow-app-host`, or in GitHub CI.
- `scripts/test.sh` fails closed (exit 2, before `xcodebuild`) when `CI` is not `true` and neither `--unit-only` nor `--allow-app-host` / `HIDDEN_ALLOW_APP_HOST_TESTS=1` is given.
- Never set `CI=true` or the opt-in on a live host to get past the guard, and never hand-run `xcodebuild test` with `-only-testing:HiddenTests`.

**Why:** an agent followed "run `scripts/test.sh` on macOS before pushing" literally and popped a permission dialog on a live desktop.
**How to apply:** before any local test run, pick `--unit-only`; if a change needs `HiddenTests` coverage, say so in the PR and let CI or a VM run it.
