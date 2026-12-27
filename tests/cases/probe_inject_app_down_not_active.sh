#!/usr/bin/env bash
# Lab 9: a web pod that is Running and not Ready because nginx itself does not
# answer is a different problem from a wrong probe path. inject must not go
# active on it. Regression: inject only looked at the pod's status and the
# refusal by the ClusterIP (found by Codex's review of 8a7cb5f).
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_APP_DOWN=1 INJECT_TIMEOUT=3 "$R/scenarios/readiness-probe-failing/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject fails while the app is down: $out"
grep -q "Baseline OK" <<<"$out" || fail "test setup: the baseline should pass: $out"
grep -q "the break could not be confirmed" <<<"$out" || fail "unexpected output: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/readiness-probe-failing/reset.sh" >/dev/null 2>&1 || fail "reset failed"
rc=0; "$R/scenarios/readiness-probe-failing/inject.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "with nginx up and 404 on the probe path, inject completes"
