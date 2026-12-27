#!/usr/bin/env bash
# Lab 9: a partial page followed by a wget error is not a working baseline.
# Regression: inject ignored wget's exit code, logged "Baseline OK" and went
# active (found by Codex's review of 8a7cb5f).
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_PARTIAL_PAGE=1 INJECT_TIMEOUT=3 "$R/scenarios/readiness-probe-failing/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject fails: $out"
! grep -q "Baseline OK" <<<"$out" || fail "a partial page passed as the baseline: $out"
expect_ne "$(state_status)" active "state is not active"
expect_eq "$(cat "$MOCK_STATE/probe-path" 2>/dev/null || echo untouched)" untouched "the probe was not changed"
