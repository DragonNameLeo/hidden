# App Store media

Pictures and preview video for the Mac App Store listing: one large headline, one grey line and the menu bar, on a quiet ground. No markings.

| Path | What |
|---|---|
| `screenshots/` | Four 2880x1800 RGB PNGs |
| `captures/` | The Settings window, General and Appearance, on a 5120x2880 screen |
| `media/draw.swift` | `draw captures OUTDIR` makes the four pictures and the layers of the video. Opens no window |
| `media/film.py` | Lays the recorded bar on the ground, fades the words and writes the 1920x1080 preview with ffmpeg |
| `media/scenes/` | The recorder and one script per scene, on a white desktop in a macOS 26 VM. They need the helper tools of the test VM |
| `media/settings/` | Lets the app draw its own Settings window at twice the size, so that the capture needs no enlargement |
| `media/demo-items/` | The stand-in menu bar icons (SF Symbols, no real app) and the Option-click |

## Drawn or captured

- Pictures 1 and 2: the bars are drawn from vector (SF Symbols, same places as in the captures), so they stay sharp. What shows and what hides is what the app does with these icons.
- Pictures 3 and 4: rows of the real Settings window, one pixel for one pixel. The strip around them is ours.
- Video: the bar is a real recording of the App Store build of tag v1.14.0 on macOS 26.6.2, enlarged 1.84 times. Taken out: the marks macOS puts in the menu bar while a screen is recorded, and the clock at the right edge.

It is not filmed on macOS 27, because the App Store version cannot hide icons there. Rendered video, raw clips and the music file are not in git.

Music: "Happy Beats / Business Moves Vol. 12" by Sascha Ende, https://ende.app, CC BY 4.0, credit in the file data.
