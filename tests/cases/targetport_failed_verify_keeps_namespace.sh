#!/usr/bin/env bash
# Lab 8: if verify fails during reset, the namespace stays, so the next reset
# checks again instead of calling the scenario recovered.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/service-wrong-targetport/inject.sh"
rc=0; WEB_ALWAYS_DOWN=1 "$R/scenarios/service-wrong-targetport/reset.sh" || rc=$?
expect_eq "$rc" 1 "reset reports not fixed"
[[ -e "$MOCK_STATE/ns" ]] || fail "namespace deleted after a failed verify"
ok "namespace kept"
rc=0; WEB_ALWAYS_DOWN=1 "$R/scenarios/service-wrong-targetport/reset.sh" || rc=$?
expect_eq "$rc" 1 "second reset verifies again"
expect_ne "$(state_status)" recovered "state not recovered"
"$R/scenarios/service-wrong-targetport/reset.sh"
expect_eq "$(state_status)" recovered "recovers once http://web works"
