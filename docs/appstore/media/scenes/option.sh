#!/bin/bash
. "$(dirname "$0")/lib.sh"
clock; groups; EDGE=520 hbar -alwaysHiddenSectionEnabled YES; pt move 880 330; sleep 1.5; shot g-tidy; pt click 987 15; pt move 880 330; shot g-click 1; pt click 987 15; sleep 1; optclick 987 15; pt move 880 330; shot g-all 1; pt click 987 15; pt move 880 330; sleep 5
roll option 8
sleep .8; pt glide 989 21 1100; sleep .35; optclick 989 21 150; sleep 3.5; wait; cat raw/option.mp4.log
