# Keep gesture reveals open for Live Activity controls

On macOS 27.3.1 with Hidden Bar 1.15.0, I reproduced the collapse
with Spotify after clicking empty menu bar space. Opening with the arrow
allowed the same control to work.

CGWindowListCopyWindowInfo showed a persistent com.apple.MenuBarAgent
window at layer 26 with bounds (0, 0, 1800, 1182). Opening the panel
produced no separate panel window. Global left mouse-down events inside
the panel had that window's NSEvent.windowNumber. The next outside click
targeted a different window at layer 0, even within the overlay bounds.
Window numbers are session-specific.

## Negative control

Keep the event forwarding and remove the overlay exception immediately
before `host.hideOffMenuBar()`. The failing test was
`RevealControllerTests.test_emptyClickReveal_keepsPanelInteractiveUntilOutsideClick`.
The output excerpts below retain only the scheme rows.

```text
Command: scripts/test.sh --unit-only --scheme direct
Exit: 1
Output:
Hidden Bar                    8.2     11.7     19.9     667       1  TESTS FAILED (direct-test.log)
Verdict: RED, as expected
```

## After the fix

```text
Command: scripts/test.sh --unit-only
Exit: 0
Output:
Hidden Bar                    4.5      7.2     11.7     668       0  ok
Hidden Bar App Store          4.1      7.3     11.4     676       0  ok
Verdict: PASS
```

A standalone run of the changed RevealController with a fake host and
empty-space hit, real display geometry and live window lookup replayed
the observed targets at the same off-bar point. Two overlay clicks kept
the bar open. The other window triggered hideOffMenuBar.

I tested the locally signed Debug-Direct build on the same Mac. After an
empty-space reveal, the Spotify controls worked and the bar could still
be dismissed with an outside click. The debug state also showed an
automatic collapse ten seconds after a gesture reveal.

## Not proven

App-hosted tests are left to CI. The exception covers off-bar events delivered to the same layer-26 agent
surface. Other controls sharing it cannot be distinguished by window ID.
Missing window information keeps the previous collapse behavior.
