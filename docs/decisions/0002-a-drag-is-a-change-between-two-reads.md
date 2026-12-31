# 0002: A drag is a change between two reads

| | |
|---|---|
| Date | 2026-11-15 |
| Status | accepted, shipped in 1.13.0 (#473) |

## Context

[0001](0001-pinned-sections.md) stores a section per app. The brief said: when the icon sits in another section than the table says, the user dragged it. That rule would undo each edit in Settings and each default for a new app at the next collapse, because macOS places a new icon on the hidden side.

## Decision

- The table changes only when an app's section differs from the **last read** and the app did not launch since that read. Each read becomes the new reference, also for a relaunched app.
- An app that is not in the table and did not just launch takes the section it is read in. So people who upgrade keep their arrangement.
- Always-hidden apps are hidden again at every collapse, on both engines. Option-click shows them until the next collapse and is not a stored mode.
- Starts of apps without a Dock icon are watched through `NSWorkspace.runningApplications`, because `didLaunchApplicationNotification` does not report them, and most menu bar apps are of that kind.

## Consequences

- An app that makes its icon again without a relaunch can look like a drag. "Ignore drags" per app (#487) is the answer to that.
- macOS applies the list only to apps in an Applications folder. A copy that runs from elsewhere hides its own arrow, so tests of hiding need the app in `/Applications`.
- The rule holds only if both reads are right. A misread separator moved apps between sections (#593), so reads that cannot be trusted are now dropped.

Notes, tests and measurements: [docs/implementation-notes/pinned-sections.md](https://github.com/consolelabs/hidden/blob/7c5061ddda4265de1f094d0aae79c0ec5dc06a71/docs/implementation-notes/pinned-sections.md).
