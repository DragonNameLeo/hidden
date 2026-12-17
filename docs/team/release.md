# Releasing

Channel: Direct GitHub Releases / Homebrew Cask (`hiddenbar`) + Mac App Store

Full build, signing, notarization, Sparkle appcast, and App Store Connect procedures live in `docs/RUNBOOK.md`.

## Steps

1. Pick the version and move the tagged lines under `## [Unreleased]` in `CHANGELOG.md` to a new `## [<version>]` section (REL-01).
2. Print the release notes: `bash scripts/release-notes.sh <version>` (REL-02).
3. Run full test verification across both Direct and App Store schemes in a Lume VM (`scripts/test.sh --allow-app-host`), or read it from green CI on the release commit. A live host runs only `scripts/test.sh --unit-only`, and `scripts/release.sh` needs `--skip-tests` there.
4. Build, sign, notarize, and package the Direct release with `scripts/release.sh`, then publish the GitHub Release and Sparkle appcast with `scripts/publish-release.sh` (updating the Homebrew cask `hiddenbar`).
5. Build and submit the Mac App Store release with `scripts/release-mas.sh` and `scripts/asc-release.py` (checking `docs/appstore/listing.json`).
