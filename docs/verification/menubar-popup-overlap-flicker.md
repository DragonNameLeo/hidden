# Verification: menu bar popup overlap and flicker fix

Menu-bar-anchored popups in `consolelabs/hidden` were audited on macOS 27.2.1 (`hb-macos2721`, 960x600 pt display, 30 pt menu bar at CG `y = 0..30`).

1. **Search palette (`PalettePlacement`, `PaletteController`):** `PalettePlacement.frame` previously computed `y = visibleFrame.maxY - gapBelowMenuBar - size.height` without a menu bar height floor. With macOS "Automatically hide and show the menu bar" enabled (or in full-screen), `visibleFrame.maxY == frame.maxY`, placing the `L101` panel at CG `y = 6`, overlapping 24 pt of the 30 pt menu bar. `PalettePlacement` now floors the menu bar lower edge using `ScreenGeometry.menuBarHeightFloor(windowHeight:defaultThickness:)` (including `safeAreaTop`, `NSStatusBar.system.thickness`, and the arrow's window height) and tracks arrows parked above the top edge during auto-hide.
2. **Menu-bar popovers (`NoHideNotice`, `ArrivalsPresenter`, `PresentationController`):** All five `NSPopover.show` call sites previously passed `preferredEdge: .minY` on `NSStatusBarButton` (which inherits `isFlipped == true`, making `.minY` its top edge) and left `animates = true`, causing a ~400 ms spring scale from a 2x1 pt origin that overshot 1 pt upward (`y = 27 -> 26 -> 25 -> 26`) before settling. `StatusPopoverAnchor.show(_:from:)` now resolves `.maxY` for flipped views, `animates` is `false`, and `ArrivalsPresenter` pre-sizes its view and follows `NSWindow.didMoveNotification` like `ArrowNoticePresenter`.
3. **Arrow context menu (`StatusMenuAnchor`):** Verified clean (`y = 30` in normal, auto-hide race, and auto-hide revealed). Unchanged.

The unit test commands below run only the non-app-hosted `HiddenBarTests` bundle (`$DD` is a temporary derived-data folder).

## Green run: unit tests (Direct and App Store schemes)

```
Command: xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/StatusMenuAnchorTests -only-testing:HiddenBarTests/PalettePlacementTests
Exit: 0
Output:
** TEST EXECUTE SUCCEEDED **
Test case 'StatusMenuAnchorTests.testStatusPopoverPreferredEdgeRespectsFlippedCoordinateSpace()' passed on 'My Mac - xctest (70111)' (0.001 seconds)
Test case 'StatusMenuAnchorTests.testStatusPopoverPreferredEdgeForStatusBarButtonIsMaxY()' passed on 'My Mac - xctest (70111)' (0.001 seconds)
Test case 'PalettePlacementTests.test_autoHideMenuBar_staysBelowMenuBarUsingArrowHeight()' passed on 'My Mac - xctest (70111)' (0.000 seconds)
Test case 'PalettePlacementTests.test_autoHideMenuBarWithParkedArrow_staysBelowMenuBarAndCenteredUnderArrow()' passed on 'My Mac - xctest (70111)' (0.000 seconds)
Test case 'PalettePlacementTests.test_notchDisplayAutoHide_clearsNotchSafeArea()' passed on 'My Mac - xctest (70111)' (0.000 seconds)
Test case 'PalettePlacementTests.test_autoHideWithNoArrow_floorsByDefaultThicknessAndSafeArea()' passed on 'My Mac - xctest (70111)' (0.000 seconds)
Test case 'PalettePlacementTests.test_stackedDisplays_parkedArrowStaysOnItsOwnDisplay()' passed on 'My Mac - xctest (70111)' (0.000 seconds)
Test case 'PalettePlacementTests.test_arrowLowerThanBarFloor_clampsBelowArrowMinY()' passed on 'My Mac - xctest (70111)' (0.000 seconds)
Verdict: PASS
```

Full `HiddenBarTests` bundle runs after the final code edit:
- `Hidden Bar` (`Debug-Direct`): 637 tests passed, 0 failed (`** TEST EXECUTE SUCCEEDED **`).
- `Hidden Bar App Store` (`Debug`): 645 tests passed, 0 failed (`** TEST EXECUTE SUCCEEDED **`).
- `build-for-testing` built both app targets and `HiddenTests` cleanly on both schemes.

## Negative control

Two breaks run through `bash scripts/negctl.sh` (green, break, red, restore, green; each exited 0).

1. Drop the menu-bar height floor in `hidden/Features/Palette/PalettePlacement.swift` (`return min(screen.visibleFrame.maxY, screen.frame.maxY - barHeight)` -> `return screen.visibleFrame.maxY`):

```
Command: nice -n 10 xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/PalettePlacementTests -testLanguage en -testRegion US
Exit: 65
Output:
** TEST FAILED **

Testing started
Test suite 'PalettePlacementTests' started on 'My Mac - xctest (90701)'
Test case 'PalettePlacementTests.test_arrowLowerThanBarFloor_clampsBelowArrowMinY()' passed on 'My Mac - xctest (90701)' (0.001 seconds)
Test case 'PalettePlacementTests.test_autoHideMenuBar_staysBelowMenuBarUsingArrowHeight()' passed on 'My Mac - xctest (90701)' (0.001 seconds)
Test case 'PalettePlacementTests.test_autoHideMenuBarWithParkedArrow_staysBelowMenuBarAndCenteredUnderArrow()' failed on 'My Mac - xctest (90701)' (0.514 seconds)
Test case 'PalettePlacementTests.test_autoHideWithNoArrow_floorsByDefaultThicknessAndSafeArea()' failed on 'My Mac - xctest (90701)' (0.001 seconds)
Test case 'PalettePlacementTests.test_centredUnderTheArrow()' passed on 'My Mac - xctest (90701)' (0.000 seconds)
Test case 'PalettePlacementTests.test_clampsToTheScreenEdges()' passed on 'My Mac - xctest (90701)' (0.001 seconds)
Test case 'PalettePlacementTests.test_followsThePointerDisplay()' passed on 'My Mac - xctest (90701)' (0.000 seconds)
Test case 'PalettePlacementTests.test_noArrowAndNoScreen()' passed on 'My Mac - xctest (90701)' (0.001 seconds)
Test case 'PalettePlacementTests.test_notchDisplayAutoHide_clearsNotchSafeArea()' failed on 'My Mac - xctest (90701)' (0.001 seconds)
Test case 'PalettePlacementTests.test_pointerOffScreen_usesTheFirstDisplay()' passed on 'My Mac - xctest (90701)' (0.001 seconds)
Test case 'PalettePlacementTests.test_stackedDisplays_parkedArrowStaysOnItsOwnDisplay()' failed on 'My Mac - xctest (90701)' (0.001 seconds)
Verdict: RED, as expected
```

2. Hardcode `.minY` in `StatusPopoverAnchor.preferredEdge` (`hidden/Features/StatusBar/StatusMenuAnchor.swift`):

```
Command: nice -n 10 xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/StatusMenuAnchorTests -testLanguage en -testRegion US
Exit: 65
Output:
Test case 'StatusMenuAnchorTests.testStatusPopoverPreferredEdgeForStatusBarButtonIsMaxY()' failed on 'My Mac - xctest (64363)' (0.705 seconds)
Test case 'StatusMenuAnchorTests.testStatusPopoverPreferredEdgeRespectsFlippedCoordinateSpace()' failed on 'My Mac - xctest (64363)' (0.001 seconds)
Verdict: RED, as expected
```

Both files were restored by `scripts/negctl.sh` and confirmed green (`exit 0`).

## Live check: macOS 27.2.1 test VM (`hb-macos2721`)

Developer ID signed `Debug-Direct` builds of `origin/develop` (`be39853`, CDHash `fe9fc291381749e4c06afd1eb4970adbbd190d72`) and of this branch (`CDHash 8f545a790198dccc5ab1ffabb05e07376c91d3c0`) were run inside `hb-macos2721` (960x600 pt display, 30 pt menu bar at CG `y = 0..30`, guest audio muted). High-frequency `CGWindowListCopyWindowInfo` polling (~120 Hz, 5 ms sleep) and VNC bursts (`hb-burst`) recorded every frame.

| Surface & mode | Before (`origin/develop`) | After (this branch) |
|---|---|---|
| Palette, auto-hide ON, bar revealed | `L101:(486,6,380,178):a=1` (24 pt overlap on menu bar) | `L101:(486,36,380,178):a=1` (6 pt below menu bar, frame 1) |
| Palette, auto-hide ON, bar parked | `L101:(486,6,380,178):a=1` (24 pt overlap on bar band) | `L101:(486,36,380,178):a=1` (6 pt below bar band, frame 1) |
| Palette, auto-hide ON, dark mode | not captured | `L101:(486,36,380,178):a=1` |
| `NoHideNotice` (normal & auto-hide) | 22 spring frames over 500 ms: `(675,27,2,1)` -> `(510,25,332,120)` -> `(513,26,326,117)` | 1 frame at `t=1767ms`: `(513,26,326,117):a=1` (light & dark) |
| `ArrivalsPresenter` (normal & auto-hide) | 21-22 spring frames over 480-500 ms: `(673,26,6,3)` -> `(480,25,392,170)` -> `(483,26,386,166)` | 1 frame at `t=1049ms` (auto-hide) / `t=1171ms` (normal): `(483,26,386,166):a=1` |
| `PresentationController` panel | 24 spring frames over 490 ms: `(664,27,3,1)` -> `(456,25,418,155)` -> `(460,26,410,151)` | 1 frame at `t=1051ms`: `(460,26,410,171):a=1` |
| `PresentationController` note | 20 spring frames over 500 ms: `(590,26,2,2)` -> `(501,25,179,52)` -> `(503,26,175,50)` | 1 frame at `t=1183ms`: `(503,26,175,50):a=1` |
| Arrow context menu (`StatusMenuAnchor`) | `L101:(585,-45,389,313):a=1`, top border at CG `y = 30` | `L101:(585,-45,389,313):a=1`, top border at CG `y = 30` |

Screenshots (before, then after in light and dark appearance):

![before: palette overlaps menu bar under auto-hide (light)](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/menubar-popup-overlap-flicker/before-palette-autohide-light.png?raw=true)
![after: palette sits cleanly below menu bar under auto-hide (light)](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/menubar-popup-overlap-flicker/after-palette-autohide-light.png?raw=true)
![after: palette sits cleanly below menu bar under auto-hide (dark)](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/menubar-popup-overlap-flicker/after-palette-autohide-dark.png?raw=true)
![after: arrow notice opens settled below arrow (light)](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/menubar-popup-overlap-flicker/after-nohide-notice-light.png?raw=true)
![after: arrow notice opens settled below arrow (dark)](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/menubar-popup-overlap-flicker/after-nohide-notice-dark.png?raw=true)

After testing, the previous guest app copy was restored and `hb-macos2721` was stopped cleanly (`lume ls` confirmed `stopped`).

## Not proven here

- App-hosted `HiddenTests` was not executed on the Mac-mini-2 host by policy (it runs on GitHub macOS CI runners).
- Live notched hardware and live multi-display setups are covered by unit tests in `PalettePlacementTests` and `StatusMenuAnchorTests`.
- `PresentationController` first-start `tip` popover was checked live before the fix and shares the same `makePopover(_:)` and `StatusPopoverAnchor.show(_:from:)` path as `panel` and `note`.
