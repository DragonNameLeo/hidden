#!/usr/bin/env python3
"""film.py FFMPEG RAW LAYERS MUSIC CLICK OUT.mp4: the App Store preview.
The bar is the real recording (30 frames a second, white desktop), enlarged 1.84 times and laid on the ground; nothing in it is redrawn.
Taken out: the purple mark and the dot that macOS puts in the menu bar while a screen is recorded, and the clock at the right edge. Words fade between the scenes."""
import subprocess as sp, sys
import numpy as np
from PIL import Image, ImageFilter
ff, raw, lay, music, click, out = sys.argv[1:7]
SCENES = [("click", 30, 150), ("click", 165, 290), ("rest", 35, 205), ("option", 35, 205)]   # clip, first and last frame
JOIN = [0, 15, 15]          # frames of the soft change of the picture after scene 1, 2, 3; scene 2 goes on where 1 ends, a few still frames later
CLICKS = [("click", 80, 0), ("click", 189, 1), ("option", 71, 3)]
L, R, X, Y, WIDE, BAR = 1386, 2316, 106, 625, 1708, 62; ROWS = 248
g = np.asarray(Image.open(f"{lay}/video-ground.png").convert("RGB")).astype(np.float32); words = [np.asarray(Image.open(f"{lay}/video-words{i + 1}.png").convert("RGB")).astype(np.float32)[:500] for i in range(4)]

def clip(name):
    b = sp.run([ff, "-loglevel", "error", "-i", f"{raw}/{name}.mp4", "-vf", f"crop={R - L}:{ROWS}:{L}:0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=sp.PIPE, check=True).stdout
    return np.frombuffer(b, np.uint8).reshape(-1, ROWS, R - L, 3)
def bar(f):
    f = np.minimum(f.astype(np.uint16) * 255 // 251, 255).astype(np.uint8); top = f[:BAR].astype(int); f[:BAR, 2258 - L:2284 - L] = 255; f[:BAR, 2292 - L:] = 255
    c = np.where((top.max(2) - top.min(2) > 10).sum(0) > 1)[0]
    for run in np.split(c, np.where(np.diff(c) > 25)[0] + 1) if len(c) else []: f[:BAR, max(0, run[0] - 8):run[-1] + 9] = 255
    im = Image.fromarray(f).resize((WIDE, round(ROWS * WIDE / (R - L))), Image.LANCZOS).filter(ImageFilter.UnsharpMask(1.6, 45, 0))
    o = g.copy(); h = 1080 - Y; o[Y:, X:X + WIDE] *= np.asarray(im)[:h].astype(np.float32) / 255; return o   # white leaves the ground as it is
clips = {n: clip(n) for n in {s[0] for s in SCENES}}
starts, t = [], 0
for i, (n, a, b) in enumerate(SCENES): starts.append(t); t += b - a - (JOIN[i] if i < 3 else 0)
total = t
def picture(t):
    now = [i for i, (n, a, b) in enumerate(SCENES) if starts[i] <= t < starts[i] + b - a]; o = bar(clips[SCENES[now[0]][0]][SCENES[now[0]][1] + t - starts[now[0]]])
    if len(now) > 1: n, a, _ = SCENES[now[1]]; k = (t - starts[now[1]] + 1) / (JOIN[now[0]] + 1); k = k * k * (3 - 2 * k); o = o * (1 - k) + bar(clips[n][a + t - starts[now[1]]]) * k
    for i in range(4):   # each line is gone before the next one comes
        s = starts[i] + (JOIN[i - 1] / 2 if i else 0); e = starts[i + 1] + JOIN[i] / 2 if i < 3 else total + 99; k = min(1, (t - s) / 9 if i else 1, (e - t) / 9)
        if k > 0: o[:500] = g[:500] + (words[i] - g[:500]) * k * k * (3 - 2 * k)
    return np.clip(o + 0.5, 0, 255).astype(np.uint8)
ms = [round((starts[s] + f - SCENES[s][1]) / 30 * 1000) for n, f, s in CLICKS]; T = total / 30
af = f"[1:a]atrim=0:{T},loudnorm=I=-26:TP=-6:LRA=7,aresample=48000,afade=t=in:d=0.8,afade=t=out:st={T - 2}:d=2[mu];[2:a]asplit=3[k0][k1][k2];" + "".join(f"[k{i}]adelay={m}:all=1[l{i}];" for i, m in enumerate(ms)) + "[mu][l0][l1][l2]amix=inputs=4:normalize=0:duration=first[a]"
p = sp.Popen([ff, "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1920x1080", "-r", "30", "-i", "-", "-i", music, "-i", click, "-filter_complex", af, "-map", "0:v", "-map", "[a]", "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-c:v", "libx264", "-profile:v", "high", "-level", "4.0", "-preset", "slow", "-crf", "12", "-maxrate", "12M", "-bufsize", "12M", "-pix_fmt", "yuv420p", "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-t", str(T), "-movflags", "+faststart", "-metadata", "title=Hidden Bar", "-metadata", "comment=Music: Happy Beats / Business Moves Vol. 12 by Sascha Ende, https://ende.app, licence CC BY 4.0, shortened and made quieter", out], stdin=sp.PIPE)
for t in range(total): p.stdin.write(picture(t).tobytes())
p.stdin.close(); p.wait(); print("frames", total, "seconds", T, "scenes at", starts, "clicks at ms", ms); sys.exit(p.returncode)
