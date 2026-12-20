#!/usr/bin/env bash
# inject.sh killed right after patching CoreDNS: reset.sh must still restore
# the exact original Corefile.
source "$(dirname "$0")/_lib.sh"
seed_corefile
rc=0; KILL_AFTER_PATCH=1 "$R/scenarios/coredns-broken/inject.sh" || rc=$?
expect_ne "$rc" 0 "inject was interrupted"
expect_ne "$(corefile_sha)" "$ORIG_SHA" "CoreDNS was left broken"
"$R/scenarios/coredns-broken/reset.sh"
expect_eq "$(corefile_sha)" "$ORIG_SHA" "reset restored the exact original Corefile"
expect_eq "$(state_status)" recovered "state is recovered"
