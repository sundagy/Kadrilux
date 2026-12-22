#!/usr/bin/env bash
set -euo pipefail
export KADRILUX_APP=$(realpath "${1:-build/kadrilux}")
export KADRILUX_RESULTS=$(realpath -m "${2:-build/test-results}")
mkdir -p "$KADRILUX_RESULTS"
cd "$(dirname "$0")"
for suite in scroll table live grid zoom language; do
    tmp=$(mktemp -d)
    trap 'rm -rf -- "$tmp"' EXIT
    env -u XDG_DATA_HOME -u XDG_STATE_HOME -u XDG_CONFIG_HOME -u XDG_CACHE_HOME \
        HOME="$tmp" XDG_RUNTIME_DIR="$tmp" QT_QPA_PLATFORM=xcb QT_QUICK_BACKEND=software \
        KADRILUX_UI_TEST=xvfb QT_SCALE_FACTOR=1 RV_STATS=1 \
        xvfb-run -a -s '-screen 0 1280x900x24' dbus-run-session -- python3 -B "$suite.py"
    rm -rf -- "$tmp"
    trap - EXIT
done
