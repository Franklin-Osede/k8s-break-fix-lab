#!/usr/bin/env bash
# Lab 8: an inject interrupted before the workload exists leaves the namespace
# without it. reset must delete that namespace and the next inject must start.
# Regression: verify failed for lack of a workload, so reset kept the namespace
# forever and it blocked every later inject.
source "$(dirname "$0")/_lib.sh"
rc=0; MOCK_APPLY_FAIL=1 "$R/scenarios/service-wrong-targetport/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "the interrupted inject fails"
[[ -e "$MOCK_STATE/ns" ]] || fail "test setup: the namespace should be left behind"
rc=0; out="$("$R/scenarios/service-wrong-targetport/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 0 "reset succeeds: $out"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "half-built namespace left"
expect_eq "$(state_status)" recovered "state recovered"
"$R/scenarios/service-wrong-targetport/inject.sh" >/dev/null 2>&1 || fail "the next inject did not start"
ok "the next inject starts"
