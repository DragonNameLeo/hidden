# Verification: smaller app and a size budget

Unsigned universal Release-Direct build, Xcode 27.3. MB means 1,000,000 bytes.

| Part | Before | After |
|---|---|---|
| App (sum of file bytes) | 8.14 MB | 7.57 MB |
| Binary | 2.59 MB | 2.33 MB |
| Assets.car | 1.69 MB | 1.39 MB |
| Zip | 3.96 MB | 3.57 MB |

The App Store `Release` build is 3.98 MB after (not measured before). Both builds hold `x86_64` and `arm64`. `Sparkle.framework` differs from the upstream artifact only by the headers and modules the embed step drops. An unsigned `xcodebuild archive` wrote `Hidden Bar.app.dSYM` with UUIDs equal to the archived binary.

## App icon

The released 1.14.0 used flat PNG icons. The layered glass icon makes `actool` pre-render bitmaps for older macOS, and the 1024 px rendition went from 143 kB to 580 kB. Turning off one effect at a time saved 2 to 13 percent and changes the look, so `icon.json` is unchanged. `ASSETCATALOG_COMPILER_OPTIMIZATION = space` stores the same bitmaps with lossless zip: 580 kB to 498 kB each.

Old on the left, new on the right, at 1024, 128 and 32 px: ![icon](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/smaller-app/icon-old-new.png?raw=true)

The pixels compared equal at all three sizes. These are the light bitmaps; dark and tinted are drawn from the layered icon, whose source did not change.

## Images

`ic_logo` is 240 px at 2x (shown at 120 pt). The three link PDFs are 24 pt, still vector. Old above, new below: ![links](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/smaller-app/link-icons-old-new.png?raw=true)

Nothing in the code refers to these four images since the Settings redesign.

## Size budget: negative control

`bash scripts/negative-control.sh` with a budget one byte under the real size.

```
Command: scripts/size-budget 'Hidden Bar.app'
Exit: 1
Output:
size-budget: app 7568013 bytes (budget 7568012)
size-budget: FAIL app is 1 bytes over budget; largest files:
    2328424  Contents/MacOS/Hidden Bar
    1387176  Contents/Resources/Assets.car
Verdict: RED, as expected
```

## Green

```
Command: scripts/size-budget 'Hidden Bar.app'
Exit: 0
Output:
size-budget: app 7568013 bytes (budget 7700000)
size-budget: ok
Verdict: PASS
```

The budget leaves room for the Developer ID signature `release.sh` adds (about 53 kB, read from 1.14.0).

`bash scripts/test-release.sh`: 64 passed, 0 failed.

## Not proven

- The new build was not started. `scripts/app-memory` was run only up to its Applications folder refusal.
- No signed, notarized or App Store archive was made.
- Unit tests run in CI on the pull request.
