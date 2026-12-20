#!/usr/bin/env bash
# Regression: verify fails during reset. The namespace must be kept, so a
# second reset verifies again instead of calling the scenario recovered.
source "$(dirname "$0")/_lib.sh"
seed_corefile
"$R/scenarios/coredns-broken/inject.sh"
rc=0; DNS_ALWAYS_BROKEN=1 "$R/scenarios/coredns-broken/reset.sh" || rc=$?
expect_eq "$rc" 1 "first reset reports not fixed"
[[ -e "$MOCK_STATE/ns" ]] || fail "namespace was deleted after a failed verify"
ok "namespace kept"
rc=0; DNS_ALWAYS_BROKEN=1 "$R/scenarios/coredns-broken/reset.sh" || rc=$?
expect_eq "$rc" 1 "second reset verifies again and still reports not fixed"
expect_ne "$(state_status)" recovered "state is not recovered"
"$R/scenarios/coredns-broken/reset.sh"
expect_eq "$(state_status)" recovered "once DNS works, reset recovers"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace not deleted after a passing verify"
ok "namespace deleted"
