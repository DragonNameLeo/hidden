# Backlog

Open work that has no issue on GitHub. Everything else is in the [issues](https://github.com/consolelabs/hidden/issues). Take a row out when it is done or has an issue.

## To build or drop

| Item | State |
|---|---|
| Menu of the hidden icons on macOS 27, off the arrow, with app icons and no Screen Recording | the rest of the epic #366, whose text does not name it; see [0001](decisions/0001-pinned-sections.md) |
| Shortcuts action for presentation mode | needs App Intents; the maintainer decides: build or drop |
| Presentation mode starts with a slideshow | needs a check with a real Keynote or PowerPoint slideshow before any code |
| App Store build on macOS 27: the user picks the visible apps from a list | needs no Accessibility, but still a private API; the maintainer decides: build or drop |
| A mark under the icon of a new app | pull request #679 draws an outline |
| Reveal gestures: a tip at first use, and a live tune of the empty-space test (`HitClassifier`) | not started |
| Palette: bundle id as second line, weight of the matched letters, main button "Open System Settings", panel width (380 pt, the design has 360), wrap of the footer | small differences from the design |

## To measure

| Item | Why |
|---|---|
| Ids of the clock and battery system items | presentation mode keeps all 64 ids (`NativeVisibilityEngine.presentationSystemItems`) and should keep only these two |
| Memory: the slow rise of about 2 MB a day on 1.13.4, one jump from 19 to 152 MB, and weeks of uptime | cause unknown on macOS 27. #670 explains growth on macOS 26 only. Numbers and next checks: [memory-soak-result.md](verification/memory-soak-result.md) |

## To check on a real Mac

- Plug a second monitor in and out while collapsed (#351 was closed without this run).
- macOS 26: always-hidden icons stay hidden after an expand, Option-click and "Show Everything" bring them back until the next collapse.
- The bar stays whole while an app records (#432), and the faded arrow and the arrow styles in a light and a dark menu bar (#173, #310).
- An installed copy updates itself through Sparkle.
- One upgrade from v1.9 or older leaves no `LauncherApplication` login item ([runbook](RUNBOOK.md#release), step 7).
