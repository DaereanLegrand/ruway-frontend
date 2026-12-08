#!/usr/bin/env bash
# =============================================================================
# opt-008-makefile-static.sh — the Makefile surface gate.
#
# Ruway's Makefile is a verbatim port of Samay's. This gate asserts that the
# surface is unchanged: the same .PHONY inventory, the same ENV guard, the same
# release vocabulary. If someone adds or renames a target here, the divergence
# from Samay becomes visible.
#
# Static assertions, then `flutter test`. Usage: bash test/opt-008-makefile-static.sh
# =============================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 2

fail=0
ok()   { printf '  ok    %s\n' "$1"; }
bad()  { printf '  FAIL  %s\n' "$1"; fail=$((fail + 1)); }

# The full Samay inventory, verbatim. Keep in the same order as the .PHONY line.
EXPECTED="help init start build dev install build-install uninstall clear clean env test
analyze check secrets hooks guard-local guard-env guard-release track-guard deploy publish
testing-kong-register
tunnel-android tunnel-waydroid signing-restore login
release bundle-install ruby-toolchain"

printf '── makefile surface (Samay parity) ──\n'

for t in $EXPECTED; do
  if grep -qE "^${t}:" Makefile; then ok "$t"; else bad "$t (missing target)"; fi
done

# Extra targets are a divergence from Samay and must not exist.
for t in bench models-clean gen l10n doctor; do
  if grep -qE "^${t}:" Makefile; then
    bad "$t (Ruway-only target leaked into the Makefile; it belongs in scripts/)"
  else
    ok "$t is not in the Makefile (scripts/ only)"
  fi
done

# ENV is required by the env-aware verbs. A dry run prints the guard's recipe
# instead of executing it, so the guard target itself is the thing to probe.
if make guard-env >/dev/null 2>&1; then
  bad "guard-env must reject an empty ENV"
else
  ok "guard-env rejects an empty ENV"
fi
if make guard-env ENV=testing-local >/dev/null 2>&1; then
  ok "guard-env accepts ENV=testing-local"
else
  bad "guard-env must accept ENV=testing-local"
fi

# App identity.
grep -q '^APP_NAME := ruway$' Makefile && ok "APP_NAME := ruway" || bad "APP_NAME must be ruway"
grep -q '^APP_ID := com.qallariy.ruway$' Makefile && ok "APP_ID := com.qallariy.ruway" || bad "APP_ID must be com.qallariy.ruway"

# The release material comes from the ops repo, not a vendored copy.
grep -q 'RELEASE_SECRETS     ?= ../../Admin/infra/tools/release-secrets.sh' Makefile \
  && ok "RELEASE_SECRETS points at Admin/infra" \
  || bad "RELEASE_SECRETS must point at ../../Admin/infra/tools/release-secrets.sh"
[ -f tools/release-secrets.sh ] && bad "a vendored tools/release-secrets.sh must not exist" || ok "no vendored release-secrets.sh"

# Simulator picker (Admin/infra/FRONTEND-STANDARD.md): one helper, Name (UDID)
# labels, UDID passed to flutter/simctl. No inline picker in the Makefile.
[ -x tools/pick_simulator.sh ] && ok "tools/pick_simulator.sh executable" || bad "tools/pick_simulator.sh missing or not executable"
bash -n tools/pick_simulator.sh 2>/dev/null && ok "bash -n pick_simulator.sh" || bad "bash -n pick_simulator.sh"
grep -q 'tools/pick_simulator.sh' Makefile && ok "Makefile uses tools/pick_simulator.sh" || bad "Makefile does not call tools/pick_simulator.sh"
grep -q 'gum choose --header "Pick a simulator:"' Makefile && bad "Makefile still has an inline simulator picker" || ok "Makefile has no inline simulator picker"

printf '\n'
if [ "$fail" -ne 0 ]; then
  printf 'makefile-static: %d failure(s).\n' "$fail"
  exit 1
fi
printf 'makefile-static: PASS\n'

# ── Ruway addition ───────────────────────────────────────────────────────────
# `make test` is Samay's Makefile verbatim and calls only this script. Ruway is
# a pure-Dart-logic app (parser, scorer, playback loop, casting) and its
# regression tests are the pin for the truncated-playback fix, so the suite runs
# here rather than as a divergent Makefile target.
printf '── dart suite ──\n'
exec flutter test
