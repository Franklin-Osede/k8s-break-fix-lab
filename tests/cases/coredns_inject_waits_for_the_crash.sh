#!/usr/bin/env bash
# inject.sh must confirm the break itself (CoreDNS crashing, no kube-dns
# endpoints), not only that the client fails. If CoreDNS never crashes, the
# scenario must not be marked active.
source "$(dirname "$0")/_lib.sh"
seed_corefile
rc=0; COREDNS_NEVER_CRASHES=1 "$R/scenarios/coredns-broken/inject.sh" || rc=$?
expect_ne "$rc" 0 "inject fails"
expect_ne "$(state_status)" active "scenario not marked active"
"$R/scenarios/coredns-broken/reset.sh"
expect_eq "$(corefile_sha)" "$ORIG_SHA" "reset restored the original Corefile"
