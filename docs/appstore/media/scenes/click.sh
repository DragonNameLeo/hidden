#!/bin/bash
. "$(dirname "$0")/lib.sh"
clock; full; hbar -alwaysHiddenSectionEnabled NO; pt click 987 15; pt move 880 330; sleep 1.5; shot full; sleep 5
roll click 11
sleep .8; pt glide 989 21 1100; sleep .35; pt click 989 21; sleep 3.4; pt click 989 21; sleep 3.4; wait; cat raw/click.mp4.log
