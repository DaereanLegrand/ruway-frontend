#!/usr/bin/env bash
# =============================================================================
# doctor.sh — "can this machine build and run Ruway?"
#
# Prints one line per requirement with ok / MISS / warn, and exits non-zero if
# anything required is missing. Safe to run at any time; it changes nothing
# except (with --fix) installing the git hook path.
#
#   bash tools/doctor.sh          # check only
#   bash tools/doctor.sh --fix    # also set core.hooksPath
# =============================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 2

FIX=0
[ "${1:-}" = "--fix" ] && FIX=1

problems=0
step() { printf '\n\033[1m%s\033[0m\n' "$1"; }
ok()   { printf '  ok    %s\n' "$1"; }
warn() { printf '  warn  %s\n' "$1"; }
miss() { printf '  MISS  %s\n' "$1"; problems=$((problems + 1)); }
have() { command -v "$1" >/dev/null 2>&1; }

step "Toolchain"
have flutter && ok "flutter ($(flutter --version 2>/dev/null | head -1 | awk '{print $2}'))" || miss "flutter"
have dart && ok "dart" || miss "dart (ships with flutter)"
have git && ok "git" || miss "git"

if [[ "$(uname)" == "Darwin" ]]; then
  have xcrun && ok "xcrun (iOS simulators/devices)" || warn "xcrun — needed only for iOS"
  have pod && ok "cocoapods" || warn "pod — not needed (this project uses Swift Package Manager)"
fi
have adb && ok "adb (Android)" || warn "adb — needed only for Android"
have gum && ok "gum (used by make init)" || warn "gum — optional, only make init needs it"

step "Project"
[ -f pubspec.yaml ] && ok "pubspec.yaml" || miss "pubspec.yaml"
[ -f assets/models/manifest.json ] && \
  ok "model manifest ($(grep -c '"name"' assets/models/manifest.json) files declared)" || \
  miss "assets/models/manifest.json"
[ -f assets/scripts/mucho_ruido.txt ] && ok "demo script" || warn "demo script missing"

if [ -d ios ] && grep -q "platform :ios" ios/Podfile 2>/dev/null; then
  warn "ios/Podfile present — Ruway uses Swift Package Manager; a Podfile forces CocoaPods"
fi
grep -q "NSMicrophoneUsageDescription" ios/Runner/Info.plist 2>/dev/null && \
  ok "iOS microphone usage description" || miss "iOS NSMicrophoneUsageDescription (rehearsal cannot record without it)"
grep -q "RECORD_AUDIO" android/app/src/main/AndroidManifest.xml 2>/dev/null && \
  ok "Android RECORD_AUDIO permission" || miss "Android RECORD_AUDIO permission"

step "Gates"
if have flutter; then
  out="$(flutter analyze 2>&1 || true)"
  err="$(printf '%s\n' "$out" | grep -E '^\s*error' | wc -l | tr -d ' ')"
  [ "${err:-0}" -eq 0 ] && ok "flutter analyze: no errors" || miss "flutter analyze: $err error(s)"
fi
if [ -d .git ]; then
  hp="$(git config core.hooksPath || true)"
  [ "$hp" = "tools/hooks" ] && ok "git hooks installed" || {
    if [ "$FIX" -eq 1 ]; then git config core.hooksPath tools/hooks && ok "git hooks installed (fixed)"; else warn "git hooks not installed — run: make hooks"; fi
  }
else
  warn "not a git repository yet — run: git init && git add -A && git commit"
fi

step "Backend"
if [ -d ../backend ]; then
  ok "../backend present"
else
  warn "../backend absent — the app runs standalone and downloads its models on device"
fi

printf '\n'
if [ "$problems" -gt 0 ]; then
  printf 'doctor: %d required item(s) missing.\n' "$problems"
  exit 1
fi
printf 'doctor: all required items present.\n'
