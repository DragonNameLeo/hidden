# System design

How Hidden Bar is built and how it hides icons (DSN-01). Keep this page current in any PR that changes architecture, state storage, or engine boundaries.

## Context

Hidden Bar is a single-process AppKit macOS menu bar utility (about 18,000 lines of Swift, minimum macOS 13 Ventura) shipped in two build targets from one Xcode project (`Hidden Bar.xcodeproj`):

- **Hidden Bar (Direct):** unsandboxed build distributed via GitHub Releases and Homebrew Cask (`hiddenbar`). Links Sparkle 2 for EdDSA-signed HTTPS self-updates and enables `HIDDENBAR_NATIVE_VISIBILITY` for macOS 27 native hiding, item catalog, palette, arrivals, and presentation mode.
- **Hidden Bar App Store:** sandboxed (`com.apple.security.app-sandbox`) build with hardened runtime, no network entitlement, no Sparkle, and `LegacyLengthEngine` only.

Both link [HotKey](https://github.com/soffes/HotKey). There is no helper app and no daemon.

```
+-------------------------------------------------------------------+
| macOS Menu Bar (right to left)                                    |
|   [Always-Hidden Sep] <-- [Hidden Icons] <-- [Sep] <-- [Arrow]    |
+-------------------------------------------------------------------+
         ^                                         ^
         | (macOS 27 Direct: Accessibility API)    | (macOS 13-26 / MAS:
         |                                         |  NSStatusItem length
         |                                         |  20pt <-> ~2x width)
+-------------------------------------------------------------------+
| Hidden Bar.app (single AppKit process, no helper daemon)          |
|   AppDelegate -> StatusBarController -> MenuBarEngine             |
|               -> HotKeyRegistry (Carbon via HotKey package)       |
|               -> SMAppService.mainApp (Login Item)                |
+-------------------------------------------------------------------+
```

## How hiding works

macOS offers no public API to hide the icons of other apps. `MenuBarEngineFactory` is the one place that picks an engine for the running OS and build.

### The length trick (`LegacyLengthEngine`)

Runs on macOS 26 and earlier, and in the App Store build on any OS. A separator status item grows to about twice the width of the widest screen and pushes every icon to its left off-screen. Collapse and expand only switch that length between 20pt and the large value.

- The menu bar repeats on every display, so the length derives from the **widest** screen (`NSScreen.screens`), never `NSScreen.main`, and is set again on `didChangeScreenParametersNotification` (display hot-plug).
- The length is bounded: `max(500, min(widestFrameWidth * 2, 10_000))`. macOS enforces a hard 10,000pt maximum on `NSStatusItem.length`.
- `isCollapsed` is derived state: `separator.length > 20`, not an equality check, so it survives a new length while collapsed.
- Icons that macOS inserts to the left of the separator, where new status items appear, are in the hidden zone by default.

### Native hiding (`NativeVisibilityEngine`)

Runs on macOS 27 and later in the direct build. It reads over Accessibility which apps sit in which section, then asks a private Apple API to keep a list of apps visible. macOS drops the restriction when Hidden Bar exits, so a crash shows every icon. Why the user's choice is stored per app and not read from positions: [0001](decisions/0001-pinned-sections.md).

## Components

```
AppDelegate
  |-- registers default preferences & runs LegacyLoginItem migration
  |-- binds global shortcuts via HotKeyRegistry (Carbon HotKey lib)
  |-- owns StatusBarController
  |     |-- manages NSStatusItem instances (arrow, separator, optional always-hidden)
  |     |-- delegates hiding/showing to MenuBarEngine (via MenuBarEngineFactory)
  |     |     |-- LegacyLengthEngine (macOS 13-26 & all App Store builds)
  |     |     `-- NativeVisibilityEngine (macOS 27+ Direct build only)
  |     |-- auto-hide one-shot Timer (re-arms while pointer is in menu bar band)
  |     |-- opt-in Hover-to-expand (.mouseMoved monitors + dwell, 0.3s by default)
  |     |-- context menu -> PreferencesWindowController
  |     |-- RevealController (RevealGestures + RevealHitTester)
  |     `-- Direct-build features (read from MenuBarItemCatalog):
  |           |-- PaletteController (PaletteModel + PaletteRanking + PaletteRevealSession)
  |           |-- ArrivalsController (ArrivalsInbox + PinnedSectionEdits)
  |           `-- PresentationController (PresentationState + DisplayMirroring)
  `-- Preferences (facade enum over UserDefaults)
        `-- posts NotificationCenter (.prefsChanged, .alwayHideToggle) -> observers
```

Key boundaries:

- **`MenuBarEngine` (`hidden/Features/StatusBar/Engine/`):** sole owner of hiding mechanics. `StatusBarController` calls `collapse`, `expand`, `updateAlwaysHiddenSection`, and `invalidateLayout`, and never mutates separator lengths directly.
- **`MenuBarItemCatalog` (`hidden/Features/StatusBar/Layout/`, Direct build):** single reader of menu bar apps (bundle id, name, icon, section, first-seen time, running state) and pinned sections; posts `.menuBarCatalogChanged`. The pure merge and diff is `MenuBarCatalogState`. Palette, Arrivals, and Presentation all consume this catalog rather than issuing independent Accessibility reads.
- **`HotKeyRegistry` and `ShortcutRecorderRow`:** every global shortcut is a `Data` preference recorded by the one `ShortcutRecorderRow` and bound by the registry, which re-reads on `.prefsChanged`. The registry never imports the hot key library; `AppDelegate` supplies the Carbon binding. A recorder refuses a combination that is already another Hidden Bar shortcut and names that one.
- **`Reveal`:** `RevealGestures` is the pure recognizer of scroll, empty click and shake (thresholds in `RevealTuning`). `RevealHitTester` tells empty bar from an icon through one Accessibility read at the pointer.
- **`Palette` (Direct build):** `PaletteModel` and `PaletteRanking` are pure; `PaletteController` owns the non-activating key panel, so typing needs no key monitor. Return runs a `PaletteRevealSession`: it allows one more app through `MenuBarEngine.allowTemporarily`, presses the icon, and puts the old list back when its menu closes, unless the user changed the bar meanwhile.
- **`Arrivals` (Direct build):** `ArrivalsInbox` is the pure decision (seen set, pending queue, answers, upgrade seeding, 24 hour lapse). `ArrivalsController` applies `newAppDefaultSection` to each new app once, through `PinnedSectionEdits.set`; Ask Me queues it in `arrivalsPending`, dots the arrow, and the prompt popover answers. One timer, set for the oldest question, runs the lapse, and a wake checks it too.
- **`Presentation` (Direct build):** `PresentationState` is the pure state machine; `PresentationController` owns the capsule status item and the panels. The engine holds one desired list (`hold(whenBar:)`) and one reconcile (`reconcileHold`), so a launch, a clock click or a re-activation never swaps the strict list back. What starts it and what ends it: [0003](decisions/0003-presentation-mode-triggers.md).
- **`PreferencesWindowController` (`hidden/Features/Settings/`, `hidden/Features/About/`):** single programmatic settings window with tabs (General, Appearance, Advanced, About, and Icons where the native engine runs). `SettingsContext` carries the build, OS and status the panes branch on; `SettingsModel.swift` keeps branching logic AppKit-free for unit testing.
- **Test isolation:** test hosts run against an isolated `UserDefaults` suite and skip Sparkle, "Move to Applications", App Store migration prompts, and saved status item positions.

What each behavior costs:

| Behavior | Mechanism | Cost when unused |
|---|---|---|
| Auto-hide | one-shot `Timer` after expand; if the pointer sits in any screen's menu bar band when it fires, it re-arms instead of collapsing | none |
| Hover-to-expand (opt-in) | `.mouseMoved` monitors and a dwell timer, installed while `hoverToExpand` is true | zero: monitor not installed |
| Self-restore | `isVisible = true` forced on our items at launch; ⌘-dragging them off would otherwise leave the app without any UI | none |
| Always-hidden section | a second separator item, gated by `alwaysHiddenSectionEnabled` | item not created |
| Reveal gestures (opt-in) | global scroll and mouse monitors; one Accessibility read at the pointer once a gesture is recognized | zero: no monitor with every reveal preference off |
| Find a hidden icon (opt-in) | one registered global shortcut; a non-activating panel over `MenuBarItemCatalog` | zero: no shortcut, no panel |
| Arrivals (opt-in Ask Me) | catalog arrival diff; one preference write per new app | none with Show It or Hide It beyond the write |
| Presentation mode (opt-in) | a strict held list in the native engine, a capsule status item, mirror and capture signals | zero: no capsule while off |

## Data

- **Preferences (`UserDefaults`):** accessed exclusively through `enum Preferences` (`hidden/Common/Preferences.swift`) and keys in `hidden/Extensions/UserDefault+Extension.swift`. Setters write and post `.prefsChanged`. There is no database or cloud sync.
- **Files (Direct build only):** a private copy of the settings of the App Store version in `~/Library/Application Support/Hidden Bar/`, written once when they can be read.
- **Login item state:** managed by macOS `SMAppService.mainApp` (macOS 13+), visible and revocable in System Settings > General > Login Items. Builds up to v1.10 registered a `com.dwarvesv.LauncherApplication` helper instead, and macOS never removes that record by itself (Apple TN3111). `SMLoginItemSetEnabled` cannot reach it once the helper is gone from the bundle (error 22), so `LegacyLoginItem` unregisters `SMAppService.mainApp`, which drops every record under the app, and registers it again. It does that once, when the old sandbox container exists (or the build is sandboxed) and launch at login is on, then sets `legacyLoginItemReset`. That is not the old `smAppServiceMigrated`, which 1.11 and 1.11.1 set even when the removal failed. With launch at login off it waits.
- **Update metadata (Direct build only):** Sparkle reads the public HTTPS appcast from GitHub Releases and verifies EdDSA signatures against `SUPublicEDKey` in `hidden/Info-Direct.plist`. `SUEnableSystemProfiling` stays off.

## Security

| | Direct build | App Store build |
|---|---|---|
| Sandbox | no | yes, `com.apple.security.app-sandbox` is the only entitlement |
| Hardened runtime | yes | yes |
| Network | Sparkle only: the appcast and the update, over HTTPS | none, no network entitlement |
| Packages | HotKey and Sparkle 2, locked by `Package.resolved` | HotKey |
| Private Apple API | yes, `MenuBarClientCore` on macOS 27, loaded with `dlopen` | none |
| Child process | one `/bin/sh` that opens the app again after a language change | none |

- An update installs only when its EdDSA signature matches `SUPublicEDKey`. The App Store binary contains no Sparkle code, framework, or Info.plist keys; the [runbook](RUNBOOK.md#direct-vs-app-store-targets) says how that split is built and checked.
- The hover and reveal monitors use the pointer position and the kind of event only. Links in the About window are fixed in the code.

## Decisions

1. **Two targets, one codebase (Direct vs App Store):** App Store sandboxing forbids Sparkle and the Accessibility reads required on macOS 27. Keeping `HIDDENBAR_NATIVE_VISIBILITY` compile-gated keeps the App Store binary clean of private/unsandboxed code while sharing UI, localization, and tests.
2. **Engine abstraction (`MenuBarEngine`):** isolates the length trick (`LegacyLengthEngine`) from `NativeVisibilityEngine` so controller logic stays testable without live `NSStatusBar` mutations.
3. **Zero background cost when opt-in features are off:** hover, scroll, shake, palette, and presentation monitors or status items are only installed while their respective preference is enabled.
4. **No external telemetry or network in App Store build:** App Store binary carries zero network entitlement and zero third-party analytics.
5. **Both builds keep the bundle id `com.dwarvesv.minimalbar`:** the migration from the App Store version and "Restore settings from the App Store version" rely on the shared id. The price is that the two builds share preferences and cannot run side by side.

Longer records are in [`decisions/`](decisions/README.md).

## Known architectural limits

- **The notch:** on macOS 26 and earlier, icons can sit behind the notch, and the length trick cannot show them there. The direct build lists them under "Show Notch Items" (`NotchOverflowController`).
- **macOS 27:** the new menu bar ignores the length trick (issue #360). The direct build hides natively; the App Store build cannot, because the sandbox blocks the Accessibility reads, and shows a notice instead (`MacOS27Notice`). What macOS 27 keeps hidden whatever we ask is in [macos27-known-limits.md](macos27-known-limits.md). How macOS 27's own overflow « behaves is measured again by [`scripts/overflow-probe`](../scripts/overflow-probe/README.md).
- **Private API:** a macOS update can remove or refuse the call that native hiding uses. Then nothing hides, every icon shows, and Settings says why.
