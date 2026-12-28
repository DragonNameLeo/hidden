#!/usr/bin/env bash
"$(dirname "$0")/../.repokit/run" --or-pass script "$0" "$@" ||
    case " $* " in *[\ =]gemini\ * | *[\ =]antigravity\ *) echo '{}' ;; esac
