# Verification: Icon Composer app icon for macOS 26/27 styles

Added `hidden/AppIcon.icon` (three unmasked `1024x1024` vector layers in `bar.svg`, `chevron-upper.svg`, and `chevron-lower.svg` plus `icon.json` with Default and Dark `fill-specializations`, `glass`, `specular`, `shadow`, and `translucency`) and wired it to both the Direct (`Hidden Bar`) and Mac App Store (`Hidden Bar App Store`) targets. Removed the redundant `hidden/Assets.xcassets/AppIcon.appiconset/` PNGs because `actool` compiles `AppIcon.icon` into both `IconImageStack` layers for macOS 26/27 and `AppIcon.icns` plus multi-sized bitmap fallbacks inside `Assets.car` for `MACOSX_DEPLOYMENT_TARGET = 13.0`.

## Green run: builds, icon stacks, and unit tests

Both schemes build cleanly and compile `AppIcon.icon` into `Assets.car` (`IconImageStack` for `NSAppearanceNameAqua`, `NSAppearanceNameDarkAqua`, and `ISAppearanceTintable`, six `IconGroup` layer entries, and `Icon Image` 32..1024px fallbacks) plus `AppIcon.icns` and `Info.plist` keys (`CFBundleIconFile=AppIcon`, `CFBundleIconName=AppIcon`).

```
Command: xcodebuild build -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Release-Direct -derivedDataPath /tmp/hb-icon-verify-direct CODE_SIGNING_ALLOWED=NO && xcodebuild build -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Release -derivedDataPath /tmp/hb-icon-verify-appstore CODE_SIGNING_ALLOWED=NO
Exit: 0
Output:
** BUILD SUCCEEDED ** (Direct: Hidden Bar / Release-Direct)
** BUILD SUCCEEDED ** (App Store: Hidden Bar App Store / Release)
Direct Info.plist: CFBundleIconFile=AppIcon CFBundleIconName=AppIcon
Direct AppIcon.icns: 47331 bytes
Direct IconImageStack appearances: ['ISAppearanceTintable', 'NSAppearanceNameAqua', 'NSAppearanceNameDarkAqua']
Direct IconGroup count: 6
App Store Info.plist: CFBundleIconFile=AppIcon CFBundleIconName=AppIcon
App Store AppIcon.icns: 47331 bytes
App Store IconImageStack appearances: ['ISAppearanceTintable', 'NSAppearanceNameAqua', 'NSAppearanceNameDarkAqua']
App Store IconGroup count: 6
Verdict: PASS
```

Host-safe unit tests across both schemes (`HiddenBarTests`):

```
Command: scripts/test.sh --unit-only
Exit: 0
Output:
selection: --unit-only: HiddenBarTests (no app host)   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   21.6     10.2     31.8     662       0  ok
Hidden Bar App Store         21.1     10.5     31.6     670       0  ok
wall clock                                     32.0
Verdict: PASS
```

## Negative control

1. Mutating `hidden/AppIcon.icon/icon.json` to clear `groups` via `scripts/negative-control.sh` leaves zero `IconGroup` entries in `Assets.car` and fails the bundle check:

```
Command: xcodebuild build -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Release-Direct -derivedDataPath /tmp/hb-icon-verify-direct CODE_SIGNING_ALLOWED=NO >/dev/null && /tmp/check-icon-bundle.sh "/tmp/hb-icon-verify-direct/Build/Products/Release-Direct/Hidden Bar.app"
Exit: 1
Output:
Info.plist: CFBundleIconFile=AppIcon CFBundleIconName=AppIcon
AppIcon.icns: 29885 bytes
IconImageStack appearances: ['ISAppearanceTintable', 'NSAppearanceNameAqua', 'NSAppearanceNameDarkAqua']
IconGroup count: 0
FAIL: expected >= 6 layered IconGroup entries, got 0
Verdict: RED, as expected
```

Broke: `python3 -c "import json; p=\"hidden/AppIcon.icon/icon.json\"; d=json.load(open(p)); d[\"groups\"]=[]; json.dump(d, open(p,\"w\"), indent=2)"` (changed: `hidden/AppIcon.icon/icon.json`). Restored with `git checkout`; the tree is clean and the bundle check returned exit 0.

2. Inspecting the current `v1.14.0` release build (`60449e8`, Developer ID signed) with the same bundle check confirms it has no `IconImageStack` or `IconGroup` assets:

```
Command: /tmp/check-icon-bundle.sh "/tmp/hb-icon-control/Hidden Bar.app"
Exit: 1
Output:
Info.plist: CFBundleIconFile=AppIcon CFBundleIconName=AppIcon
AppIcon.icns: 27159 bytes
IconImageStack appearances: []
IconGroup count: 0
FAIL: expected ['ISAppearanceTintable', 'NSAppearanceNameAqua', 'NSAppearanceNameDarkAqua'], got []
Verdict: RED, as expected
```

3. Live macOS 27.2.1 (`26B131`) Lume VM `hb-macos2721` screenshots showing Finder `/Applications`, the Dock tile, and System Settings > Appearance > Icon & widget style for `v1.14.0` (control) vs this PR build (after):

| Style | Control (`v1.14.0`, flat PNG) | PR build (`AppIcon.icon`) |
|---|---|---|
| Default | ![control default](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/control-default.png?raw=true) | ![after default](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/after-default.png?raw=true) |
| Dark | ![control dark](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/control-dark.png?raw=true) | ![after dark](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/after-dark.png?raw=true) |
| Clear (glass) | ![control clear](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/control-clear.png?raw=true) | ![after clear](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/after-clear.png?raw=true) |
| Tinted | ![control tinted](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/control-tinted.png?raw=true) | ![after tinted](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/glass-dark-tinted-icon/after-tinted.png?raw=true) |

In `control-dark.png`, macOS leaves `v1.14.0` white while surrounding Apple icons turn dark; in `control-clear.png` and `control-tinted.png`, macOS falls back to flat inversion/tinting. In `after-*.png`, all four styles render native layered glass matching neighboring Apple icons.

## Not proven

- Runtime icon rendering on macOS 13, 14, or 15 was not booted in a separate VM; backward compatibility relies on `actool` compiling `AppIcon.icns` (47,331 bytes, visually checked via `iconutil`) and legacy `Icon Image` / `MultiSized Image` renditions inside `Assets.car`.
- App-hosted `HiddenTests` were not run on the live Mac host (`AGENTS.md` VER-01); they run on GitHub Actions CI for both schemes.
