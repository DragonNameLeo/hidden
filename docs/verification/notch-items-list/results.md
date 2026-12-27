# "Show Notch Items" lists only what the notch hides

MacBook Pro 14-inch (notch from x = 663 to 848), macOS 26.6.2, one external display to the left, Debug-Direct build of this branch.

## The menu

| Before (`develop`) | After, dark | After, light | After, German |
|---|---|---|---|
| ![before](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/notch-items-list/before-dark.png?raw=true) | ![after dark](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/notch-items-list/after-dark.png?raw=true) | ![after light](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/notch-items-list/after-light.png?raw=true) | ![after German](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/notch-items-list/after-german.png?raw=true) |

The four images are the menu `NotchOverflowController.buildOverflowMenu` builds for the same four example extras, two left of the boundary and two right of it. They were rendered from the controller with injected extras, not from a live menu bar, so that no real app names appear.

## Live checks

Each check opened the list through the `show-notch-items` debug hook and compared its rows with what the window server reports (`kCGWindowIsOnscreen` of the status window under each item).

| State | Listed | Window server says not drawn |
|---|---|---|
| Expanded, one icon left out just right of the safe area (x = 859) | that icon | that icon |
| Expanded, a 156 pt filler pushing three icons behind the notch | those three | those three |
| Collapsed, three test icons parked at x ≈ -3000 | the bar expanded first; the list opened 0.49 s after the command, on the built-in display, with the two test icons that were then behind the notch | those two |

- No row carried a warning mark in any state.
- Choosing a row opened that icon's own menu at x = 827, y = 34 (just below the notch). The pointer did not move.
- After closing the list the bar stayed expanded (auto-collapse off).

## What the classification was measured against

Eight recorded menu-bar states, 107 scored icons: the shipped rule (x left of the safe-area boundary) got 77 right, a boundary plus a measured margin 106, the window-server flag 107. On 19 solid-colour test icons the flag agreed with screenshot pixels every time. Reading the window list returned the same bounds and flags from a process without Screen Recording permission.

## Not checked

- macOS 13 to 15 (whether a left-out item's window reports off screen there). The boundary remains the fallback when no window hosts an extra.
- A full-screen Space with the menu bar auto-hidden. The fallback for "no extra is drawn at all" is covered by a unit test only.
