# 0003: What starts and ends presentation mode

| | |
|---|---|
| Date | 2026-11-16 |
| Status | accepted, shipped in 1.13.0 (#504, #509) |

## Context

Presentation mode hides every app icon while others see the screen. The question was which signals macOS gives without a new permission. Measured on macOS 27.2.1:

| Signal | Usable | Why |
|---|---|---|
| Display is mirrored | yes | `CGDisplayIsInMirrorSet`, read on the screen parameters notice |
| A display was added | no | a projector looks the same as a desk monitor |
| Slideshow in Keynote or PowerPoint | not proven | needs a check with a real slideshow |
| Screen sharing or recording by another app | no | macOS has no public signal for it, with or without Screen Recording |
| Microphone or camera in use | yes | readable without a permission |

## Decision

- It starts by hand (menu or shortcut), or when a display is mirrored if that switch is on. A start by mirroring ends with the mirroring or when the user stops it; a start by hand ends by hand.
- It never claims to notice screen sharing.
- It pauses by the same rule as the main bar: with "show the whole bar when a camera or microphone turns on" on, a capture that starts lifts the hiding once, and it comes back after a quiet time of 2.5 seconds. A capture that runs already does not lift it.
- One function computes the list to hold from the present state, and one place applies it. If macOS refuses the list, everything shows and the capsule says so.
- A start by hand does not survive a relaunch, so a crash never hides icons again by itself.
- Panels on the shared screen give counts and never name an app.

## Consequences

- Zoom, Meet and Teams need a start by hand.
- All system items of macOS stay visible while presenting, until the ids of clock and battery are measured, see [BACKLOG](../BACKLOG.md).

Probes and their output: [docs/implementation-notes/presentation-mode-spike.md](https://github.com/consolelabs/hidden/blob/7c5061ddda4265de1f094d0aae79c0ec5dc06a71/docs/implementation-notes/presentation-mode-spike.md). The plan and rulings of the whole run: [docs/megagoals/next-features](https://github.com/consolelabs/hidden/tree/7c5061ddda4265de1f094d0aae79c0ec5dc06a71/docs/megagoals/next-features).
