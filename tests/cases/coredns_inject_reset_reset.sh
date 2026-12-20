#!/usr/bin/env bash
# Normal path: inject, reset, reset again.
source "$(dirname "$0")/_lib.sh"
seed_corefile
"$R/scenarios/coredns-broken/inject.sh"
grep -q 'cluster.locall' "$MOCK_STATE/Corefile" || fail "Corefile not broken after inject"
"$R/scenarios/coredns-broken/reset.sh"
expect_eq "$(corefile_sha)" "$ORIG_SHA" "first reset restored the Corefile"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace still there"
"$R/scenarios/coredns-broken/reset.sh"
expect_eq "$(state_status)" recovered "second reset is a no-op and state is recovered"
