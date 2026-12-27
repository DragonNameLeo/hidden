# Verification: honest UI when macOS 27.4 blocks hiding

When macOS refuses the menu-bar visibility restriction for good (macOS 27.4 Beta 1, issue 646), Hidden Bar now latches the native engine as unavailable. Settings shows an orange card, the arrow shows a notice, later collapses answer at once and auto-collapse stops. Any other failure stays recoverable.

## Green run: the new tests

```
Command: xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -only-testing:HiddenBarTests/OSBlockedVisibilityTests -only-testing:HiddenBarTests/VisibilityRefusalClassifierTests
Exit: 0
Output:
** TEST EXECUTE SUCCEEDED **
Test case 'OSBlockedVisibilityTests.testClientCoreRefusalLatchesAndAnswersWithTheDedicatedReason()' passed
Test case 'OSBlockedVisibilityTests.testLaterCollapseAndExpandNeverTouchTheServiceOrTheBar()' passed
Test case 'OSBlockedVisibilityTests.testRefusalReleasesAnythingHeld()' passed
Test case 'OSBlockedVisibilityTests.testSettingsHearsTheLatchLive()' passed
Test case 'OSBlockedVisibilityTests.testSuccessfulActivationStillCollapses()' passed
Test case 'OSBlockedVisibilityTests.testTimeoutDoesNotLatch()' passed
Test case 'OSBlockedVisibilityTests.testUnrelatedFailureDoesNotLatch()' passed
Test case 'OSBlockedVisibilityTests.testWrappedXPCServerRefusalLatchesToo()' passed
Test case 'OSBlockedVisibilityTests.testXPCServerRefusalLatchesToo()' passed
Test case 'VisibilityRefusalClassifierTests.testAnEndlessChainStopsAtTheDepthLimit()' passed
Test case 'VisibilityRefusalClassifierTests.testClientCoreRefusalMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testOtherErrorsDoNotMatch()' passed
Test case 'VisibilityRefusalClassifierTests.testRefusalNestedTwoLevelsDeepMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderAnUnderlyingErrorMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderMultipleUnderlyingErrorsMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testXPCServerRefusalMatches()' passed
Verdict: PASS
```

The same change also adds tests in `HiddenTests/AutoCollapseRetryTests.swift` (auto-collapse stops after one request; a manual click shows the notice), `HiddenTests/NoHideNoticeTests.swift` (plain words, no button) and `HiddenBarTests/SettingsModelTests.swift` (card state).

## Negative control

Broken: the code comparison in `VisibilityRestrictionRefusal.matches` became `$0.code == error.code + 100`, so no real refusal matches.

```
Command: xcodebuild test-without-building ... (same two suites, with the break applied)
Exit: 65
Output:
** TEST EXECUTE FAILED **
Test case 'OSBlockedVisibilityTests.testClientCoreRefusalLatchesAndAnswersWithTheDedicatedReason()' failed
Test case 'OSBlockedVisibilityTests.testLaterCollapseAndExpandNeverTouchTheServiceOrTheBar()' failed
Test case 'OSBlockedVisibilityTests.testRefusalReleasesAnythingHeld()' failed
Test case 'OSBlockedVisibilityTests.testSettingsHearsTheLatchLive()' failed
Test case 'OSBlockedVisibilityTests.testWrappedXPCServerRefusalLatchesToo()' failed
Test case 'OSBlockedVisibilityTests.testXPCServerRefusalLatchesToo()' failed
Test case 'VisibilityRefusalClassifierTests.testClientCoreRefusalMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testRefusalNestedTwoLevelsDeepMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderAnUnderlyingErrorMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderMultipleUnderlyingErrorsMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testXPCServerRefusalMatches()' failed
Verdict: RED, as expected
```

The break was reverted with `git checkout`, and the green run above was taken from the restored file. The unrelated-error, timeout and success tests stay green in the red run, so the engine stays recoverable for every other failure.

## Live: macOS 27.4 Beta 1 (26D5036g), Developer ID signed build

Build: `hb-vm-build` of this branch at 35aa8cb (Developer ID, team W777S7V8TN, cdhash 9816a4ae...). Guest: `hb-macos274`, installed into `/Applications`, launched with `open --stderr /tmp/hb-pr.log`.

```
Command: grep NativeVisibility /tmp/hb-pr.log   (guest, lines about the refusal)
Exit: 0
Output:
2026-12-17 06:51:58.146 Hidden Bar[834:6068] NativeVisibility: activation refused for good: The operation couldn’t be completed. (MenuBarClientCore.VisibilityRestrictionError error 1.)
2026-12-17 06:51:58.147 Hidden Bar[834:259] NativeVisibility: this version of macOS blocked the menu-bar visibility restriction, so Hidden Bar cannot hide icons
Verdict: PASS
```

```
Command: /usr/bin/log show ... "calling acquireAssertion" for the app's pid   (guest, taken after the arrow click too)
Exit: 0
Output:
1
Verdict: PASS
```

- One `acquireAssertion` request reached macOS. Auto-collapse did not retry, and the arrow click made none.
- The public line shows in the unified log without `<private>` redaction.
- Settings > General shows the orange card, not the green "Hidden Bar is working" card.
- The arrow click shows the notice.

Screenshots (before, then after):

![before: v1.13.4 stays green](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/macos-274-visibility-blocked-ux/v1.13.4-silent-failure.png?raw=true)
![after: Settings card](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/macos-274-visibility-blocked-ux/pr-settings-warning.png?raw=true)
![after: arrow notice](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/macos-274-visibility-blocked-ux/pr-arrow-notice.png?raw=true)

## Not proven here

- Full `scripts/test.sh` run: HiddenBarTests passed (630 direct, 638 App Store, 0 failures). In the same direct run the HiddenTests host reported "test runner hung before establishing connection" (seen on earlier runs in this cache too). Run alone, HiddenTests passed: 341 tests, 0 failures.
- Dark mode and a non-English locale were not shot live. Locale tests (`LocaleCoverageTests`) pass for all 15 locales.
- `bash scripts/check.sh` is run by CI on the PR (the local hook blocks it in this session).
