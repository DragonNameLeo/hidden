# Security Policy

## Reporting a vulnerability

Do not open a public GitHub issue for a security vulnerability. Report it privately using either of these channels:

- **GitHub Security Advisories:** open a private vulnerability report on [consolelabs/hidden](https://github.com/consolelabs/hidden/security/advisories/new).
- **Email:** send details to `support@console.so`. <!-- tenant-leak: allow public support address -->

Please include:
- The Hidden Bar version and distribution channel (Direct GitHub/Homebrew build or Mac App Store build).
- Your macOS version and steps to reproduce the issue.
- Any relevant crash logs, screenshots, or proof-of-concept details.

We aim to acknowledge reports within a few business days and coordinate disclosure timelines case by case.

## Supported versions

Security fixes are shipped on the latest release for macOS 13 (Ventura) and later across both the Direct build (GitHub Releases / Homebrew Cask `hiddenbar`) and the Mac App Store build.

## Scope

In scope:
- The Hidden Bar macOS application (`hidden/`), both Direct and App Store targets.
- Sparkle update verification (`SUPublicEDKey`, appcast signature handling) in the Direct build.
- Release, packaging, and CI scripts in this repository (`scripts/`, `.github/`).

Out of scope:
- Unofficial third-party mirrors or websites distributing Hidden Bar outside GitHub Releases, Homebrew Cask `hiddenbar`, and the Mac App Store.
- macOS system limitations documented in `docs/SYSTEM-DESIGN.md` and `docs/macos27-known-limits.md`.
