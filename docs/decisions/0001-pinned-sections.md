# 0001: Pinned sections instead of a second bar

| | |
|---|---|
| Date | 2026-11-15 |
| Status | accepted, shipped in 1.13.0 (#473) |

## Context

Hidden Bar read the section of an app from where its icon sat at that moment. macOS puts a new or relaunched icon at the far left, which is the hidden side, and no public API lets one app move the icon of another. Most reports of the epic #366 come from that: #107, #224, #233, #242, #334.

## Options

| | A: second bar with proxies | B: pinned sections | C: small patches |
|---|---|---|---|
| Icons drift to another section | partly fixed | fixed (macOS 27, direct build) | not fixed |
| Always-hidden icons stay hidden | partly | yes (macOS 27, direct build) | partly |
| Focus, Now Playing, Live Activities | partly | no, a limit of macOS | partly |
| New permission | Screen Recording, optional | none | none |
| Works in the App Store build | no | no | yes |
| Size | large | medium | small |

## Decision

B, with C for macOS 26 and earlier. The user's choice is stored per app in a table; the position of an icon only edits that table. A second bar with pictures of the icons is out: it needs Screen Recording, window capture of single items no longer works on macOS 27, and it leaves the drift as it is.

- The direct build on macOS 27 is the main product. App Store and older macOS get fixes only.
- An app that was never seen starts as Visible.
- We accept the private API `MenuBarClientCore`. When it fails, every icon shows.

## Consequences

- The left-to-right order inside a section cannot be kept (#233): that would need fake ⌘-drags.
- App Store users gain nothing from B.
- Still open from the plan: a menu of the hidden icons, see [BACKLOG](../BACKLOG.md).

The full brief, with the table of issues and the products we compared: [docs/briefs](https://github.com/consolelabs/hidden/tree/7c5061ddda4265de1f094d0aae79c0ec5dc06a71/docs/briefs).
