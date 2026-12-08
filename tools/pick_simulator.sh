#!/usr/bin/env bash
# pick_simulator.sh — resolve an iOS simulator by UDID.
#
# Canonical chooser for every frontend (Admin/infra/FRONTEND-STANDARD.md). A
# booted simulator is shown to the human as "Name (UDID)" so duplicate device
# names are never ambiguous; the value printed for the caller is ALWAYS the UDID,
# because that is what `flutter run -d` and `xcrun simctl` accept unambiguously.
#
# Usage:
#   pick_simulator.sh --pick     one booted sim: print its UDID; several: gum
#                                choose "Name (UDID)"; none: print nothing.
#   pick_simulator.sh --all      every booted sim UDID, one per line; none: nothing.
#   pick_simulator.sh --default  first *available* iPhone UDID (caller boots it).
#
# --all/--default never prompt. Errors go to stderr; stdout stays empty on
# failure so `$(...)` never captures a stray message.
set -euo pipefail

mode="${1:---pick}"

case "$mode" in
  --pick|--all|--default) ;;
  *) echo "usage: pick_simulator.sh --pick|--all|--default" >&2; exit 2 ;;
esac

devices_json() {
  xcrun simctl list devices "$1" -j 2>/dev/null || true
}

# --default: first available iPhone (simctl lists runtimes newest first).
if [ "$mode" = "--default" ]; then
  devices_json available | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for runtime in data.get("devices", {}).values():
    for d in runtime:
        if d.get("isAvailable", True) and "iPhone" in d.get("name", ""):
            udid = d.get("udid", "")
            if udid:
                print(udid)
                sys.exit(0)
'
  exit 0
fi

booted_json="$(devices_json booted)"
if [ -z "$booted_json" ]; then
  exit 0
fi

if [ "$mode" = "--all" ]; then
  printf '%s' "$booted_json" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for runtime in data.get("devices", {}).values():
    for d in runtime:
        udid = d.get("udid", "")
        if udid:
            print(udid)
'
  exit 0
fi

# --pick: name<TAB>udid pairs, in simctl order.
pairs="$(printf '%s' "$booted_json" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for runtime in data.get("devices", {}).values():
    for d in runtime:
        name, udid = d.get("name", ""), d.get("udid", "")
        if name and udid:
            print(name + "\t" + udid)
')"

if [ -z "$pairs" ]; then
  exit 0
fi

count="$(printf '%s\n' "$pairs" | wc -l | tr -d ' ')"
if [ "$count" -eq 1 ]; then
  printf '%s\n' "$pairs" | cut -f2
  exit 0
fi

labels="$(printf '%s\n' "$pairs" | python3 -c '
import sys
for line in sys.stdin:
    line = line.rstrip("\n")
    if not line:
        continue
    name, udid = line.split("\t", 1)
    print(name + " (" + udid + ")")
')"

if ! command -v gum >/dev/null 2>&1; then
  echo "Multiple booted simulators and gum is not installed:" >&2
  printf '%s\n' "$labels" >&2
  exit 1
fi

picked="$(printf '%s\n' "$labels" | gum choose --header "Pick a simulator:")" || exit 1
[ -n "$picked" ] || exit 1

# Map the chosen "Name (UDID)" label back to its UDID.
printf '%s\n' "$pairs" | python3 -c '
import sys
picked = sys.argv[1]
for line in sys.stdin:
    line = line.rstrip("\n")
    if not line:
        continue
    name, udid = line.split("\t", 1)
    if picked == name + " (" + udid + ")":
        print(udid)
        sys.exit(0)
sys.exit(1)
' "$picked"
