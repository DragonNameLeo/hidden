#!/usr/bin/env bash
exec "$(dirname "$0")/../.repokit/run" --or-stop script "$0" "$@"
