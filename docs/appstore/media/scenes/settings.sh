#!/bin/bash
. "$(dirname "$0")/lib.sh"
# the Settings window, drawn by the app itself at BIG times the size, on the display mode with the most pixels
modes 2560 1440; sleep 2; pkill -x "Hidden Bar"; sleep .5
for t in "General 230" "Appearance 0"; do read -r tab down <<<"$t"
env DYLD_INSERT_LIBRARIES=$HOME/hbset/Big.app/Contents/Frameworks/big.dylib BIG=2 TAB=$tab DOWN=$down "$HOME/hbset/Big.app/Contents/MacOS/Hidden Bar" -isShowPreferences YES -isAutoHide NO -arrowStyle arrow -hoverToExpand YES -AppleShowScrollBars WhenScrolling >big-$tab.log 2>&1 & sleep 5; pt move 2500 1400; ax "Hidden Bar" list; shot big-$tab .5; pkill -x "Hidden Bar"; sleep .8; tail -2 big-$tab.log; done; modes 1280 720
