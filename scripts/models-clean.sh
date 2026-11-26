#!/usr/bin/env bash
# Removes the downloaded speech models on a booted simulator (they are
# re-downloadable from the app).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

APP_ID="com.qallariy.ruway"
DEV="$(xcrun simctl list devices booted | awk -F '[()]' '/Booted/ {print $2; exit}')"
[ -n "$DEV" ] || { echo "No booted simulator." >&2; exit 0; }

DATA="$(xcrun simctl get_app_container "$DEV" "$APP_ID" data 2>/dev/null || true)"
if [ -z "$DATA" ]; then echo "$APP_ID is not installed on $DEV."; exit 0; fi

rm -rf "$DATA/Library/Application Support/models"
echo "models cleared on $DEV"
