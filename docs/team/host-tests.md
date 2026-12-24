# Host test boundary

App-hosted `HiddenTests` and launching `Hidden Bar.app` never run on a live host such as the Mini. `HiddenTests` sets `TEST_HOST` to `Hidden Bar.app`, which starts a second app on the live desktop (extra menu bar icon, permission prompts, shared `UserDefaults`). `HiddenBarTests` has no host and is safe.

- Live Mac host: `scripts/test.sh --unit-only` runs `HiddenBarTests` only, for both schemes, and never launches the app.
- App-hosted `HiddenTests` and UI or VNC checks run only in a Lume VM (`hb-macos2721` or `hb-macos274`) with `scripts/test.sh --allow-app-host`, or in GitHub CI.
- `scripts/test.sh` exits 2 before `xcodebuild` unless `CI=true`, `--unit-only`, or `--allow-app-host` / `HIDDEN_ALLOW_APP_HOST_TESTS=1` is set.
- Never pass `CI=true` or the opt-in on a live host. Never hand-run `xcodebuild test` with `-only-testing:HiddenTests`.

Why: running `scripts/test.sh` bare on a live desktop popped a permission dialog.
