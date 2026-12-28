#!/usr/bin/env bash
"$(dirname "$0")/../.repokit/run" --or-stop script "$0" "$@" && exit
case " $* " in *' --agent antigravity '* | *' --agent=antigravity '*)
    echo '{"decision":"deny","reason":"repokit: the guard did not start, so nothing was checked"}'
    exit 0 ;;
esac
exit 2
