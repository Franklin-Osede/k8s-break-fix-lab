#!/usr/bin/env bash
# Lab 9: after the probe change, inject.sh waits for evidence that the break
# works (wget in the client gets Connection refused). A kubectl exec / API
# error is not that evidence: inject must fail, never mark the state active.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_EXEC_DOWN_AFTER_BREAK=1 INJECT_TIMEOUT=3 "$R/scenarios/readiness-probe-failing/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject fails when the break cannot be confirmed: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/readiness-probe-failing/reset.sh" >/dev/null 2>&1
expect_eq "$(state_status)" recovered "a reset recovers afterwards"
