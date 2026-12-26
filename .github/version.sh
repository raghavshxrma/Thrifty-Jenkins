#!/usr/bin/env bash
# Prints the version of a commit, by default HEAD: year.monthday.number, such as 2026.1226.5 for the 5th commit of Dec 26, 2026 (UTC).
# It depends only on the git history, so the same commit always gets the same version, and a later one on main a higher version.
# Three numbers without leading zeros, each below 65535: the service's updater and Windows program versions need that.
set -euo pipefail
if [ "$(git rev-parse --is-shallow-repository)" != false ]; then echo "The whole git history is needed." >&2; exit 1; fi
# Oldest first. A commit dated before its parent, from a wrong clock, counts for the parent's day.
TZ=UTC git log --first-parent --reverse --date=format-local:%Y%m%d --format=%cd "${1:-HEAD}" |
    awk '$1+0>day {day=$1+0;n=0} {n++} END {printf "%d.%d.%d\n",int(day/10000),day%10000,n}'
