#!/bin/bash
. "$(dirname "$0")/lib.sh"
clock; hbar -alwaysHiddenSectionEnabled NO -hoverToExpand YES -collapseWhenPointerLeaves YES; pt move 720 330; sleep 2; shot tidy; sleep 4
roll rest 8
sleep .8; pt glide 768 17 1100; sleep 3; pt glide 740 300 900; sleep 1.6; wait
