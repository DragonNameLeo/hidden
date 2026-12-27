# Changelog

## [Unreleased]

## [1.15.0] (2026-12-27)

### Added
- app: add Icon Composer app icon supporting macOS default, dark, clear (glass), and tinted styles.

### Fixed
- native: on macOS 27 (direct build), with Pinned sections and the Always Hidden section both on, ⌘-dragging an icon left of the arrow and then back right of it restores the app to Visible ([#676](https://github.com/consolelabs/hidden/issues/676)).
- app: the Icons tab in Settings opens at once with a long list of apps.

## [1.14.0] (2026-12-18)

### Added
- settings: Settings › General › "Also show hidden icons when you": "Wait before showing" sets how long the pointer rests on the menu bar before hover to expand opens it (Instantly, 0.1, 0.2, 0.3, 0.5 or 1 second; 0.3 by default), and "Hide when the pointer leaves the menu bar" collapses the bar as soon as the pointer leaves it. Hiding on leave acts only once the pointer has been on the bar since it expanded, and waits while a menu or popup from an icon, the Settings window or Hidden Bar's own menu is open. Both rows are translated in every language. `defaults write com.dwarvesv.minimalbar collapseWhenPointerLeavesDelay -float <seconds>` adds a grace before hiding (0 to 5).
- l10n: Brazilian Portuguese (pt-BR) translation: every string, the app menu, and the Settings › General › "App language" list, where it shows as "português (Brasil)".
- l10n: Korean (ko) translation of every string and the app menu, using the terms macOS uses in Korean (메뉴 막대, 시스템 설정, 손쉬운 사용, 휴지통, 응용 프로그램). Settings › General › "App language" lists it as "한국어".
- status-bar: on macOS 27 (direct build), double-click the arrow or press the keyboard shortcut twice to expand the bar and open macOS's « button too, for the icons that do not fit in the menu bar. Turn it on in Settings › General › "Also open « on a double click"; it is off by default. A single click or press still acts at once and never waits for a second one. When every icon fits, or « is open already, the second press only leaves the bar expanded ([#589](https://github.com/consolelabs/hidden/issues/589)).

### Fixed
- status-bar: hover-to-expand now reveals hidden icons in about 0.3 seconds. The pointer resting on Hidden Bar's own arrow or separator never started the hover timer, because a global mouse monitor gets no events for the app's own windows, so the bar only expanded after the pointer moved onto another part of the menu bar. A local monitor now covers those windows, the timer keeps running while the run loop tracks events, and the dwell is down from 0.5 to 0.3 seconds. The wait can be changed in Settings (see Added) or with `defaults write com.dwarvesv.minimalbar hoverToExpandDelay -float <seconds>` (0 to 5).
- status-bar: keep the "Find a hidden icon" search palette and menu-bar popovers (NoHideNotice, new-app prompt, and presentation popovers) cleanly below the menu bar from frame 1 without overlapping the bar under menu bar auto-hide or jumping via spring overshoot.
- status-bar: keep auto-collapse pointer deferral, hover-to-expand, and reveal gestures (scroll, empty-click, shake) working when "Automatically hide and show the menu bar" is on by sharing the auto-hide-safe menu bar height floor across all band checks.
- autostart: adopt an existing macOS Login Items registration at launch instead of unregistering it when the in-app preference is still off ([#613](https://github.com/consolelabs/hidden/issues/613)).
- native: on macOS 27 (direct build), an app that starts while icons are hidden now shows up in Settings › Icons and follows its section without relaunching Hidden Bar. Before, it was only found at the next collapse from a fully shown bar, which Pinned sections with an always-hidden app never reach. Hidden Bar now reads that app's own icon one, three and ten seconds after it starts, and an open Icons list updates at once. XPC services and app extensions, which cannot own an icon, no longer trigger a hide-list swap when they start ([#618](https://github.com/dwarvesf/hidden/issues/618)).
- clock: on macOS 27 (direct build), a click on the clock that lands while Hidden Bar is swapping its hide list is now held for up to two seconds and replayed when the swap ends, instead of being dropped. Every other reason a click is not acted on now leaves one line in the log ([#604](https://github.com/dwarvesf/hidden/issues/604), [#616](https://github.com/dwarvesf/hidden/issues/616)).
- notch: "Show Notch Items" (notch Macs, macOS 26 and earlier, direct build): the list opens at once. Hidden Bar asked every running app for its icons one after another and froze until the apps that never answer had each timed out, about 15 seconds on a busy session. It now asks them all at the same time.
- status-bar: the menu of the separator and of a right-click on the arrow opens in full under the menu bar. With "Automatically hide and show the menu bar" on, it used to open at the top edge of the screen with a scroll caret and its first items cut off ([#619](https://github.com/consolelabs/hidden/issues/619)).
- notch: "Show Notch Items" lists the icons macOS left out for the notch, and only those. With the bar collapsed it used to mark every icon Hidden Bar had hidden itself as "Hidden Behind Notch", and choosing one opened its menu off screen; it now expands the bar first and lists as soon as the icons stop moving, within one second. An icon macOS did not draw just right of the notch used to be listed as visible; Hidden Bar now asks the window server what is drawn. The rows are plain: the warning mark, the bold text and the faded icon made rows that work look like errors. Icons that are visible are no longer listed.
- clock: on macOS 27 (direct build), a click on the clock in the top or bottom 4 points of the menu bar now opens Notification Center while icons are hidden. macOS takes a click anywhere in the bar's 30 points of height, but Hidden Bar only watched the clock's own 22 points, so a click made at the very top edge of the screen, where the pointer lands when it is flicked up, did nothing ([#604](https://github.com/consolelabs/hidden/issues/604), [#616](https://github.com/consolelabs/hidden/issues/616)).
- native: on macOS 27 (direct build), with Pinned sections on, the "macOS extras" row in Settings › Icons set to Visible and the pause switch in Advanced on, the bar now stays whole for a Live Activity, Focus or Now Playing item that macOS put left of the arrow. A new Live Activity lands there (the reporter could not ⌘-drag it out), so it was hidden on every collapse whatever the row said. Tick "Ignore drags" on that row to keep it Visible when other extras come and go. A Live Activity is now named "Live Activity" in the arrow notice and in Advanced, not "Clockangel" ([#610](https://github.com/consolelabs/hidden/issues/610)).
- native: on macOS 27 (direct build), an app whose icon shows up long after the app starts, because it signs in or syncs first, is now found and listed in Settings › Icons. Hidden Bar read a new app's icon only in the first ten seconds after it started and then waited for the next collapse from a fully shown bar, which Pinned sections with an always-hidden app never reach, so the app stayed unlisted until Hidden Bar restarted. The reads now go on for seven minutes, spaced further apart ([#612](https://github.com/consolelabs/hidden/issues/612)).
- native: on macOS 27 (direct build), with Pinned sections and the Always Hidden section on, an app set to Hidden in Settings › Icons no longer moves to Always Hidden by itself. An app that starts while icons are hidden is read without the always-hidden separator, which is out of the bar then, so its icon only counted as left of the arrow; Hidden Bar recorded that as Hidden. macOS often puts such an icon far left, in the Always Hidden section, so the next read from a fully shown bar (after an Option-click) found it there, took the difference for a ⌘-drag, and overwrote the choice. Such a read now keeps what Hidden Bar knew, and a read from a fully shown bar logs every section it changes.
- native: on macOS 27 (direct build), with the Always Hidden section on, the pause switch in Settings › Advanced now keeps the bar whole for an app that runs from outside Applications. Before, the expanded bar still held a hide list for the Always Hidden section, and macOS hid that app on every expand, even though the switch listed it as a blocker. Holding the bar whole now also shows the Always Hidden section until the app quits or you turn the switch off, and turning the switch on or off takes effect at once on an expanded bar ([#637](https://github.com/consolelabs/hidden/issues/637)).
- native: on macOS 27 (direct build), an app that was already running when Hidden Bar started is now found and listed in Settings › Icons when the menu bar has no room left. Hidden Bar's own arrow pushed the leftmost icons out of a full bar, and on a Mac with a notch macOS drops them without the overflow chevron, so the read looked complete and those apps were then hidden as unknown on every collapse. A read of a bar full up to the notch now counts as incomplete, and after such a read Hidden Bar reads the bar once more when the collapse has made room.
- native: on macOS 27.4 Beta 1 (direct build), when macOS refuses to let Hidden Bar hide icons, Hidden Bar now says so. Before, Settings › General kept saying "Hidden Bar is working", auto-collapse retried three times, and a click on the arrow did nothing and told you nothing. Now Settings shows an orange card, "macOS blocks hiding on this version", the arrow shows a notice with the same words, auto-collapse stops after the first refusal, and every icon stays visible. Other failures, such as a timeout, still retry as before ([#646](https://github.com/consolelabs/hidden/issues/646)).

## v1.13.4 (2026-11-23)

### Added
- Settings › General › "App language": follow macOS, or pick any language the build ships. The list uses each language's own name, so 简体中文 is findable while the app is in another language. The choice is stored where macOS keeps an app's own language, so it takes effect after Hidden Bar restarts; macOS's per-app language panel writes the same value. The new row is translated in all 13 languages.
- Settings › Advanced › "Restore settings from the App Store version" (direct build): copies the settings the App Store version saved back into this version, any time, after a confirmation. Hidden Bar also keeps a private copy of those settings in `~/Library/Application Support/Hidden Bar/` the first time it can read them, so they stay reachable if macOS later blocks the App Store container or the App Store copy is removed.

### Fixed
- Settings: a long pane no longer cuts off its last rows. The window now measures the pane after its text wraps, and scrolls when the pane is taller than the window. In some languages the Advanced tab hid its bottom row.
- Switching from the App Store version: the import offer can no longer be lost for good. It used to appear once, and only while this version still had default settings. The Accessibility prompt no longer opens over the import alert, and the log now says why the offer did or did not show ("AppStoreMigration: import offer skipped: ...").

## v1.13.3 (2026-11-23)

### Added
- Direct build on macOS 27: when a click on the arrow or the hotkey hides nothing, a short note under the arrow says why and what to do (running outside Applications, an icon macOS cannot keep visible while the pause switch is on, Accessibility missing, or every icon sitting right of the arrow). It shows once per reason per launch, never for auto-hide.

### Fixed
- macOS 26: auto-hide no longer waits on a notification banner. A banner puts up the same screen-tall Notification Center window as the panel, and the 26 check took any such window for the open panel, so a run of notifications held auto-hide for as long as they lasted (up to 10 minutes after the last one). Without Accessibility, which macOS 26 does not need for hiding, the window alone is no longer taken for the panel; with it, only the panel's Edit Widgets control counts ([#579](https://github.com/dwarvesf/hidden/issues/579)).
- macOS 27 (direct build): when macOS refuses the updated hide list after an app starts, the icons that were hidden stay hidden. The bar used to show every hidden icon with a collapsed arrow and no auto-hide until you clicked the arrow; now it either stays collapsed or shows the expanded arrow and auto-hide retries.

## v1.13.2 (2026-11-19)

### Fixed
- macOS 27 (direct build): icons can hide even when Hidden Bar starts with an already overflowing menu bar. Failed automatic hides stop after three attempts; turning auto-hide off and on allows another three attempts, and popups from newly launched apps hold auto-hide immediately ([#549](https://github.com/consolelabs/hidden/pull/549)).
- Auto-hide no longer waits on a screen-edge window one or two points wide, such as the hot border a KVM switch draws, and it now sees a menu bar popup that starts a few points above the bar ([#548](https://github.com/dwarvesf/hidden/issues/548)).
- macOS 27 (direct build): clicking the clock while the bar is collapsed no longer moves the pointer to the middle of the clock. Hidden Bar now repeats the click where the pointer already is ([#547](https://github.com/dwarvesf/hidden/issues/547)).
- macOS 27 (direct build): clicks just beside the clock, in the padding macOS also treats as the clock, now open Notification Center while the bar is collapsed. They used to highlight the clock and do nothing ([#547](https://github.com/dwarvesf/hidden/issues/547)).
- Auto-hide no longer waits on a side panel that is as tall as the screen, such as a notes app's strip along the screen edge and the panel it opens, even when that app has a menu bar icon ([#524](https://github.com/dwarvesf/hidden/issues/524)).
- Auto-hide no longer waits on an app's own window that was already on screen before the bar expanded, such as NotchNook, a side notes strip or a KVM border. Only a window that appears after the bar expands counts as a popup (system panels such as Control Center always count) ([#524](https://github.com/dwarvesf/hidden/issues/524)).
- Auto-hide works while the Settings window is open. It used to wait for the window to close even with "Make room for icons while they are shown" off, and Settings opens at every launch by default, so the bar could stay expanded for good. With the option on, auto-hide still waits for the window, as the collapse would close it mid-edit.
- Upgrading through 1.11 or 1.11.1 now removes the old "LauncherApplication" login item too. Those versions marked the cleanup done even when it failed, so the 1.13.1 cleanup skipped these Macs. With "Open Hidden Bar at login" on, Hidden Bar turns its login item off and on once more at the next launch; with it off, nothing is touched ([#456](https://github.com/dwarvesf/hidden/issues/456)).
- macOS 27 (direct build): a plain notification no longer holds auto-hide for up to 10 minutes. macOS keeps a screen-tall Notification Center window up under a notification, and auto-hide took it for the open panel. It now checks that the panel itself is open (it has Edit Widgets) before waiting ([#524](https://github.com/dwarvesf/hidden/issues/524)).
- Every language is complete again: Arabic, Chinese (Simplified and Traditional), Croatian, French, German, Italian, Japanese, Polish, Turkish, Ukrainian and Vietnamese. The Settings window, the notch and « button notices, the presentation mode texts and the arrow style names are now translated instead of falling back to English. Most of these translations have had no native review yet, so corrections are welcome ([#557](https://github.com/dwarvesf/hidden/issues/557)).

### Changed
- When auto-hide holds back because of the Settings window, the new-apps prompt, Notification Center, the palette or the pointer sitting in the menu bar, the log now says which, once per expansion. The reason line ("AutoCollapse: holding for ...") is readable in Console; the app behind a popup hold and other details are in the stderr log, which the manual's "Capture a log" shows how to save. The lines for a collapse macOS never answered and for "hiding unavailable" are readable in Console too.

## v1.13.1 (2026-11-18)

### Added
- Settings › Advanced › "Right-click on the arrow": Show menu (the default, unchanged) or Show always-hidden icons. The second brings back the right-click of Hidden Bar before 1.11, which showed the always-hidden icons like Option-click does, so a Mac used without a keyboard (a TV, a remote) can reach them. The menu then opens with Option-right-click.
- Direct build on macOS 27: when you expand the bar and some of the revealed icons do not fit (on a notched MacBook, right of the notch), macOS puts them into its own « button. Hidden Bar now says so once, after an expand by click or hotkey: "Some icons do not fit in the menu bar, so macOS moved them into its own « button. Click « to see them. To make room, move icons you rarely use to the always-hidden section." It never shows again, and the collapse notice from before stays separate.

### Changed
- Hidden Bar is now published by Console Labs. About, the privacy policy, the README, the App Store listing and the macOS 27 notice name Console Labs and link to console.so or github.com/consolelabs/hidden; the "Follow on X" row is gone from About. The app id, signing identity and update feed are unchanged, so updates and settings carry over.
- The support email shown in About and in the privacy policy is now support@console.so (it was macos@d.foundation).
- Settings › Advanced: the switch "Show all icons while macOS hides one right of the arrow" is now "Pause hiding while macOS shows Now Playing, Focus and similar items", with a note that Hidden Bar hides nothing while one of them shows. Same stored setting, same behavior ([#446](https://github.com/dwarvesf/hidden/issues/446)).

### Fixed
- Switching from the App Store version on macOS 27 (direct build) loses nothing: settings import even when the App Store copy is running at launch, "Open Hidden Bar at login" stays on and opens the new copy (after Import or "Not now"), a failed move of the App Store copy to the Trash says so, and an older direct version (1.8 to 1.12) still running gets "Quit and Switch" instead of a silent quit. The status card says "a temporary folder" instead of a random folder name, and the README, the manual and the macOS 27 notice say to remove the App Store copy before `brew install --cask hiddenbar`. The migration alerts and the macOS 27 notice are now localized.
- macOS 27 (direct build): clicking the clock while the bar is collapsed opens Notification Center again when a notification is still on screen. A notification that stays up across a collapse (such as macOS's "App Background Activity" at login) uses the same window as the panel, so Hidden Bar took it for an open panel and ignored the click. Hidden Bar now checks that the panel itself is open (it has Edit Widgets) before treating a click as one that closes it.
- macOS 14 and later: "Use the full menu bar on expanding" now takes focus. Hidden Bar became a regular app but never the active one, so the front app's menus kept the bar and the option did nothing, in full screen too. It now takes the active state from the front app, and collapsing hands focus back ([#142](https://github.com/dwarvesf/hidden/issues/142)).
- Test runs no longer read or write Hidden Bar's real preferences or act on the installed app. A test host uses its own preferences suite, and skips the "Move to Applications" offer, the App Store migration prompts, Sparkle and the saved arrow positions, so a test run cannot trash or move the installed copy.
- macOS 27 (direct build): Little Snitch's icon no longer hides on every collapse. Little Snitch turns Accessibility off for its apps, so Hidden Bar could not see its icon, left it off the list of apps to keep, and macOS hid it wherever it sat. Hidden Bar now keeps an app it cannot see visible, as it does for an app that does not answer. Its position stays unknown, so to hide it, set it to Hidden in Settings › Icons. This likely also covers [#514](https://github.com/dwarvesf/hidden/issues/514), whose app was not identified ([#502](https://github.com/dwarvesf/hidden/issues/502)).
- Upgrading from a version before 1.11 (the GitHub builds up to 1.10 or the App Store build) no longer leaves the old "LauncherApplication" login item behind. System Settings › General › Login Items & Extensions lists it inside "Hidden Bar" under Allow in the Background, not as a row of its own, and the old cleanup failed on every launch. Now, with "Open Hidden Bar at login" on, Hidden Bar turns its login item off and on once, which removes the old one. With it off, nothing is touched until you turn it on. If the cleanup fails, the log says once where the row is and how to remove it ([#456](https://github.com/dwarvesf/hidden/issues/456)).
- macOS 27 (direct build): Hidden Bar no longer stays stuck when macOS never answers a collapse. The unanswered collapse used to block every later one, so arrow clicks and auto-hide were ignored. Hidden Bar now gives a collapse 10 seconds, then logs one line, settles expanded and re-arms auto-hide ([#523](https://github.com/dwarvesf/hidden/issues/523)).
- Memory no longer grows with every audio or camera change. Hidden Bar never removed the listeners it registered for them, so 1.13.0 held about 28,000 after 5 hours. They are now removed ([#386](https://github.com/dwarvesf/hidden/issues/386)).
- macOS 27 (direct build): an app that runs its menu bar from outside an Applications folder (iStat Menus 7 runs it from Application Support) is now named instead of vanishing unexplained. macOS 27 hides such an app even when Hidden Bar allows it, so Settings lists it under "macOS 27 also hides", and with "Pause hiding while macOS shows Now Playing, Focus and similar items" on, a collapse keeps the bar whole while it sits right of the arrow ([#521](https://github.com/dwarvesf/hidden/issues/521)).

## v1.13.0 (2026-11-16)

Four ways to reach and control your icons, all opt-in: with every default left alone, 1.13.0 behaves exactly like 1.12.0. None needs a new permission: they use the Accessibility permission hiding already asks for, plus the pointer and scroll monitors hover-to-expand already uses. They never read your screen.

### Added
- **Reveal without aiming** (off by default; Settings › General › "Also show hidden icons when you"). Show the hidden icons without hitting the small arrow: "Scroll down on the menu bar" (scroll up hides them again), "Click empty space in the menu bar" and "Shake the pointer at the top of the screen". Clicking anywhere off the menu bar hides what a gesture showed. Scroll and shake also work in the App Store build; the empty-click row is direct build only, because it needs Accessibility to tell empty space from an icon ([#493](https://github.com/dwarvesf/hidden/pull/493)).
- **Find a hidden icon** (off until you record a shortcut; Settings › General › "Find a hidden icon"; direct build on macOS 27). The shortcut opens a search under the arrow that lists your running hidden apps. Type a few letters of a name or bundle id, then press Return to open that app's own menu without expanding the bar; the app hides again when the menu closes. Command-Return moves the app to visible, Option-Return to always hidden. Once a shortcut is set, the arrow's right-click menu also offers "Find a Hidden Icon..." ([#505](https://github.com/dwarvesf/hidden/pull/505)).
- **Ask about new menu bar apps** (default Show It, which is the 1.12 behavior; Settings › Icons › "When an app adds a new icon": Ask Me, Show It or Hide It; direct build on macOS 27, only with Pinned sections on). With Ask Me, a new app stays visible, the arrow gets a dot, and clicking the arrow asks once, from a popover, whether to show it, hide it or always hide it. Hidden Bar remembers the answer, also after a restart. Apps still waiting for an answer sit first in the Icons list with a NEW tag, and an unanswered question lapses after 24 hours ([#503](https://github.com/dwarvesf/hidden/pull/503)).
- **Presentation mode** (off by default; Settings › General › "Presentation mode"; direct build on macOS 27). While it is on, every third-party app icon is hidden (macOS's own items stay), and the apps you list as "Sensitive apps" stay hidden even if you click the arrow. Start it with your own shortcut (Settings › General › Presentation mode › "Keyboard shortcut") or the arrow's right-click menu, "Start Presentation Mode". A "Presenting" capsule shows how many apps are hidden and stops it; it names no app, since the screen may be shared. The first time it starts, a short tip under the capsule says what is hidden and how to stop it, once, and Settings has a "How it works" note. "Turn on automatically" starts it when a display is mirrored. It follows the "Show all icons when the microphone or camera turns on" switch: with the switch on, a microphone or camera that turns on while presenting pauses hiding once, so macOS can show the capsule that names the app using it, and nothing is hidden meanwhile, sensitive apps included; "Hide again" or any collapse resumes, and hiding resumes by itself when capture ends. With the switch off it never pauses, and a capture already on when presenting starts does not pause it. Reveal gestures and the new-app question wait while presenting, and the find-a-hidden-icon search leaves your sensitive apps out of its list ([#504](https://github.com/dwarvesf/hidden/pull/504), [#509](https://github.com/dwarvesf/hidden/pull/509)).

### Changed
- Settings › General now scrolls when it is taller than the window (the window stops at 720 pt), so the new rows never push it off a small screen ([#504](https://github.com/dwarvesf/hidden/pull/504)).
- The shortcut recorder is one shared control for every shortcut. A bare letter is refused and the old shortcut stays; letting go of every modifier, or pressing Escape, cancels without clearing the stored shortcut; a shortcut that is also used by another Hidden Bar shortcut is refused, with a small orange triangle naming the other ([#497](https://github.com/dwarvesf/hidden/pull/497)).
- The hover setting moved into the new "Also show hidden icons when you" group, with the same stored value ([#493](https://github.com/dwarvesf/hidden/pull/493)).

### Fixed
- Settings › Icons and General keep their cards on the same left and right edges when macOS shows scroll bars all the time: the list's scroller sits inside its card, and nothing is clipped at the right.
- Settings › Icons: the row of an app that is not running (with Remove) is as tall as the other rows, and "Ignore drags" now says in its tooltip and in the note above the list what it does.
- Right-clicking the arrow is hardened: only a plain left click toggles the bar or opens the new-app question, and a popover hanging from the arrow closes before the context menu opens.

### Notes
- Direct build only: palette, arrivals and presentation need macOS 27 and Accessibility. The App Store build keeps scroll and shake reveal; it has no empty-click row.
- Not in this release: an automatic slideshow trigger for presentation mode (it needs a live Keynote or PowerPoint check first) and a Shortcuts action. See the backlog.


## v1.12.0 (never released separately, ships inside 1.13.0)

A redesigned Settings window, pinned sections (beta) on macOS 27, and the fixes from the unreleased 1.11.3 hotfix, which ships as part of this release.

### Fixed
- An app that keeps the microphone open (Wispr Flow, Krisp, Discord, dictation tools) no longer stops the bar from hiding. This was a 1.11.2 regression from the recording-indicator fix (#432). Now the bar expands once when the microphone or a camera turns on, and you can collapse it again as usual. A Settings checkbox, "Show all icons when the microphone or camera turns on", turns that off ([#475](https://github.com/dwarvesf/hidden/pull/475)).
- macOS 27, direct build: when Hidden Bar runs from outside /Applications (Downloads or ~/Applications, for example), it no longer hides its own arrow. It hides nothing until you move it to /Applications ([#475](https://github.com/dwarvesf/hidden/pull/475), [#479](https://github.com/dwarvesf/hidden/pull/479)).
- Switching from the App Store build has no dead ends: if the App Store copy is running, Hidden Bar asks to quit it and switch instead of quitting silently; the offer to move to /Applications shows even if you keep the App Store copy; and when /Applications cannot take it, an alert says what to do ([#479](https://github.com/dwarvesf/hidden/pull/479)).

### Added
- Direct build: switching from the App Store build offers to import your settings, which used to reset ([#464](https://github.com/dwarvesf/hidden/issues/464)), then to move the App Store copy to the Trash, and to move Hidden Bar to /Applications if it runs from somewhere else. Each offer shows once and does nothing until you click ([#474](https://github.com/dwarvesf/hidden/pull/474)).
- App Store build on macOS 27: the notice now shows the `brew install --cask hiddenbar` command ([#474](https://github.com/dwarvesf/hidden/pull/474)).

### Changed
- Shift-click the arrow to expand with the full menu bar for that one expansion, without turning on "Use the full menu bar on expanding" (#482).
- Redesigned Settings window: tabs for General, Appearance, Advanced and About, grouped rows with plain labels, and a status card that says whether Hidden Bar is working and what to do if not. Every setting keeps its stored value ([#481](https://github.com/dwarvesf/hidden/pull/481)).
- The menu bar preview draws the arrow as the edge on macOS 27 (direct build) and the "|" separator elsewhere; the overlapping guide arrow is gone.
- "Automatically hide icon after" and its delay are one "Hide icons again" popup with a Never choice.
- About shows which build you run, links the changelog, and (direct build) has Check for Updates. X replaces Twitter.
- The app icon follows the macOS icon margin and shadow, so it no longer looks oversized in the Dock ([#198](https://github.com/dwarvesf/hidden/issues/198); [#485](https://github.com/dwarvesf/hidden/pull/485)).
- On macOS 27, the notch settings row and the "Show Notch Items" menu item are gone: macOS 27 never puts icons behind the notch, it moves them into its own « button.

### macOS 27 (direct build)
- On a full menu bar, macOS 27 can move the Hidden Bar arrow into its own « button. After you collapse, Hidden Bar now checks for this and, once, says how to reach the arrow: click «, or use the hotkey.
- Pinned sections (beta, on by default): each app keeps the section you gave it when it restarts, instead of falling into the hidden section where macOS puts a relaunched icon. Apps seen for the first time start visible. Settings › Icons lists your menu-bar apps with a section choice per app and "Reset all to visible" (#366, #334, #107; [#473](https://github.com/dwarvesf/hidden/pull/473)).
- Apps set to always hidden stay hidden when the bar expands (#224).
- Menu-bar apps without a Dock icon are now noticed when they start, so they get their section back too.
- Icons has a per-app "Ignore drags" option for apps that recreate their icon without restarting (SwiftBar, BitBar), so their section stays put ([#487](https://github.com/dwarvesf/hidden/pull/487)).
- The Icons pane opens fast, shows real names and icons for system services and app helpers, and tells same-named apps apart.
- Icons marks apps that are not running with "Not running" and lets you remove them from the list. An app you remove comes back as a new app the next time it runs.

### macOS 26 and earlier
- The always-hidden section stays hidden when the bar expands; Option-click shows it until the next collapse (#224).
- "Show Everything" in the arrow's right-click menu shows the always-hidden section to recover icons lost there (#242).

## v1.11.2 (2026-11-15)

Mostly macOS 27 fixes for the direct download build, plus auto-update. Thanks to everyone whose pull requests went into this release: @lllyt8, @bhaveshnigam, @Shigo-45, @kwvg, @renovys, @goosefraba, @DanishjeetSingh, @khallmark, @richarddemann, @antib0t, @Metekilic, @voltangle and @gmcinalli.

### macOS 27 (direct build)
- Clicking the clock while the bar is collapsed opens Notification Center again: the bar expands, the panel opens, and the bar collapses once the panel closes. A bar you expanded yourself is left as it is (#410, #421, #435, #454; #467 by @lllyt8, building on #453 by @bhaveshnigam).
- A clock click within about a second of collapsing no longer leaves the bar stuck until you quit.
- Icons you keep right of the arrow stay visible: third-party items that macOS 27 could not keep visible (Raycast, iStat Menus, apps without a bundle identifier) and slow-to-answer apps are no longer hidden (#443, #429, #465, #446).
- macOS's own extras that macOS 27 hides anyway (Focus, Now Playing, Siri, Stage Manager) are listed in Preferences, with an opt-in "pause hiding" that keeps them visible while they sit right of the arrow (#444, #436, #442, #440, #413, #412, #411, #414).
- The microphone and camera indicators no longer stay hidden: while any app uses the microphone or a camera, the whole bar shows, then hides again when that stops (#432, #437; based on #438 by @khallmark).
- The always-hidden section works: Option-click shows it, and its separator hides with its section (#458, #464; #445 by @Shigo-45).
- The Time Machine extra and other SystemUIServer items follow the arrow like any other icon (#424; #425 by @renovys).
- An app that starts while the bar is collapsed returns to its last known section; an app never seen before shows.
- Preferences explains a missing Accessibility permission with an "Open Settings" button, and an arrow click that cannot hide opens Preferences (#433 by @richarddemann).
- Faster start: menu-bar apps are scanned concurrently, with one retry for slow apps (#450 by @goosefraba).
- The always-hidden tutorial says to drag the translucent bar left of the arrow, since macOS 27 has no "|" separator. This text is English in every language for now.

### Added
- Direct build only: Sparkle auto-update. Context menu "Check for Updates...", plus an "Automatically check for updates" checkbox in Preferences (#220, #197). Updates are EdDSA-signed and served from the GitHub release's `appcast.xml`. The App Store build is unchanged and contains no Sparkle.
- Arrow style picker in Preferences: arrow, chevron, dot or line (#310).
- Optional near-invisible collapsed arrow, off by default (#173).
- Preferences checkbox for hover-to-expand (it was `defaults write` only). It takes effect at once, without relaunching.
- Turkish, Ukrainian and Italian translations (#101; #320 by @Metekilic, #226 by @voltangle, #196 by @gmcinalli).
- App Store build on macOS 27: a one-time notice that the sandboxed build cannot hide icons there, with a link to the direct download (#448, #430, #393).
- README lists the official download sources (#462).

### Fixed
- Multi-display: sections are measured on the same display's menu bar as the arrow, so icons no longer vanish when the arrow sits on another display, and items macOS drops from a narrow, overflowing menu bar keep their last section (#390).
- macOS 26 and earlier: the launch collapse waits for macOS to place new items, so the arrow can no longer hide itself (#336, #381 by @antib0t).
- No Dock icon when "use full menu bar on expanding" is off (#423, #463; #460 by @kwvg).
- Auto-collapse waits while a menu-bar popup is open, then collapses after it closes (#319).
- Upgrading from the App Store build: the legacy login-item cleanup retries on the next launch if it fails, instead of being marked done (#456).
- Lower memory use: auto-hide checks no longer create the Preferences window (#447 by @DanishjeetSingh).
- Preferences: no stray "Custom View" label, and the tab switcher is centered (#460 by @kwvg).
- MANUAL explains why the date can be missing from the clock while the bar is collapsed on macOS 26 and earlier (#207).

## v1.11.1 (2026-09-18)

### Fixed
- macOS 27: the Preferences window showed a "Custom View" placeholder instead of the General/About tabs, and the label overlapped the window once clicked (#406).

## v1.11 (2026-09-18)

Requires macOS 13 Ventura or later. (Pre-Ventura users: stay on
[v1.10](https://github.com/dwarvesf/hidden/releases/tag/v1.10).)

### Added
- Opt-in hover-to-expand: set `defaults write com.dwarvesv.minimalbar hoverToExpand -bool true` to expand the bar when the pointer dwells in the menu bar.
- Right-clicking the expand/collapse arrow now opens the same context menu as the separator, so Preferences is reachable from the control you already click.

### Fixed
- macOS 27 (direct download build): hiding works again (#360) using macOS 27's native menu-bar visibility instead of widening the separator, which macOS 27 ejects from the bar. The arrow is the boundary: icons ⌘-dragged to its left hide when collapsed. Needs the Accessibility permission, and Hidden Bar must run from /Applications. Hiding is per app, and macOS's own items always stay visible. The App Store build is unchanged for now.
- Enabling the always-hidden section at runtime no longer creates an invisible (0pt) separator.
- Multi-display: the collapse width is now sized for the widest attached screen, so icons no longer leak on wider external monitors; the width re-applies on display hot-plug.
- Auto-collapse no longer fires while you are interacting with the menu bar (the timer defers and re-arms while the pointer is in the bar).
- The Preferences window no longer closes when auto-collapse fires with "use full menu bar on expanding" enabled (#170, #66, #151).
- Status items that were dragged off the bar are restored at launch instead of leaving the app unreachable.
- Fixed constraint and observer leaks in the tutorial view rebuild.
- Tutorial strings and F-key shortcut labels now render correctly (no more private-use glyphs).

### Changed
- Start-at-login now uses `SMAppService` (macOS 13+); the legacy launcher helper was removed and any leftover login item is deauthorized automatically on first launch.
- Pinned the HotKey dependency to an exact version and removed an unused file-access entitlement and dead code (no behavior change).

### Known / in progress
- macOS 27, App Store build: hiding still does not work (#360). Native hiding needs Accessibility reads that the App Sandbox blocks; an App Store approach is tracked separately.
- New menu-bar icons can appear in the hidden zone because macOS inserts them at the far left; ⌘-drag them to the right of the separator (see the manual). A built-in pin is part of the planned redesign.
