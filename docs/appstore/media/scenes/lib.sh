#!/bin/bash
# lib.sh: the scenes of Hidden Bar on macOS 26, on a white desktop. Runs in the VM; ax, pt, modes, curscale are tools of the test VM.
cd ~/hbset || exit 1; PATH=$HOME/hbset:$HOME/med:$HOME/b3/bin:$PATH; mkdir -p raw sp
S() { echo lume | sudo -S -p '' "$@"; }
clock() { S systemsetup -setusingnetworktime off >/dev/null 2>&1; S date 011209412027 >/dev/null; }
icon() { nohup ./DemoIcon "$@" >/dev/null 2>&1 & }
stay() { pkill -x DemoIcon; sleep .3; icon cloud.fill Weather 200; icon timer Timer 235; }
# seven icons that hide
full() { stay; icon bolt.fill Energy 400; icon doc.on.clipboard.fill Clipboard 435; icon cup.and.saucer.fill Coffee 470; icon paintpalette.fill Colours 505; icon camera.fill Camera 540; icon thermometer.medium Heat 575; icon music.note Music 610; sleep 1; }
# three that hide, three that stay hidden
groups() { stay; icon bolt.fill Energy 400; icon doc.on.clipboard.fill Clipboard 435; icon cup.and.saucer.fill Coffee 470; icon shield.lefthalf.filled Shield 740; icon waveform Sound 775; icon globe Network 810; sleep 1; }
hbar() { pkill -x "Hidden Bar"; sleep .6; open -n -g "$HOME/hbset/Hidden Bar.app" --args -isShowPreferences NO -isAutoHide NO -arrowStyle arrow "-NSStatusItem Preferred Position hiddenbar_expandcollapse" 290 "-NSStatusItem Preferred Position hiddenbar_separate" 320 "-NSStatusItem Preferred Position hiddenbar_terminate" "${EDGE:-690}" "$@"; sleep 2; }
shot() { sleep "${2:-0.4}"; screencapture -x -D 1 "sp/$1.png"; }
roll() { perl -e "alarm 40; exec @ARGV" rec30 "$2" "raw/$1.mp4" 0 0 1280 720 0 & for _ in $(seq 100); do [ -e "raw/$1.mp4.on" ] && break; sleep .05; done; }
