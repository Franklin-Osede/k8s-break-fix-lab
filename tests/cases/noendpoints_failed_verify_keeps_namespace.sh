#!/usr/bin/env bash
# Lab 6: if verify fails during reset, the namespace stays, so the next reset
# checks again instead of calling the scenario recovered.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/service-no-endpoints/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rc=0; WEB_ALWAYS_DOWN=1 "$R/scenarios/service-no-endpoints/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 1 "reset reports not fixed"
[[ -e "$MOCK_STATE/ns" ]] || fail "namespace deleted after a failed verify"
expect_ne "$(state_status)" recovered "state not recovered"
"$R/scenarios/service-no-endpoints/reset.sh" >/dev/null 2>&1 || fail "final reset failed"
expect_eq "$(state_status)" recovered "recovers once http://web works"
