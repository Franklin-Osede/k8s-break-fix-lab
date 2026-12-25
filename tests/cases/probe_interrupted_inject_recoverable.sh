#!/usr/bin/env bash
# Lab 9: an inject interrupted after creating the namespace but before the
# workload exists must be recoverable. reset.sh must remove the namespace this
# scenario created (there is nothing to verify), so the next inject can start.
source "$(dirname "$0")/_lib.sh"
rc=0; MOCK_APPLY_FAIL=1 "$R/scenarios/readiness-probe-failing/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "the interrupted inject fails"
[[ -e "$MOCK_STATE/ns" ]] || fail "test setup: the namespace should be left behind"
ok "the namespace is left behind without its workload"
rc=0; out="$("$R/scenarios/readiness-probe-failing/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 0 "reset succeeds: $out"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "reset kept the half-built namespace"
ok "reset removed the half-built namespace"
expect_eq "$(state_status)" recovered "state recovered"
rc=0; "$R/scenarios/readiness-probe-failing/inject.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "the next inject starts"
"$R/scenarios/readiness-probe-failing/reset.sh" >/dev/null 2>&1
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace still there after the final reset"
ok "final reset leaves a clean environment"
