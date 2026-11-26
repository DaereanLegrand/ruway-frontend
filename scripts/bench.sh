#!/usr/bin/env bash
# On-device speech benchmark. Needs the model files on the host.
#
#   BENCH_DIR=$HOME/Downloads/ruway-models bash scripts/bench.sh [device-id]
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

if [ -z "${BENCH_DIR:-}" ]; then
  echo "BENCH_DIR=<dir with supertonic3/ and nemo-es/> is required" >&2
  exit 2
fi

DEVICE="${1:-}"
if [ -z "$DEVICE" ]; then
  DEVICE="$(xcrun simctl list devices booted | awk -F '[()]' '/Booted/ {print $2; exit}')"
fi
[ -n "$DEVICE" ] || { echo "No booted simulator. Pass a device id." >&2; exit 1; }

exec flutter test integration_test/tts_bench_test.dart -d "$DEVICE" \
  --dart-define=BENCH_DIR="$BENCH_DIR"
