#!/usr/bin/env bash
# The namespace lookup fails during reset: never "recovered".
source "$(dirname "$0")/_lib.sh"
seed_corefile
"$R/scenarios/coredns-broken/inject.sh"
rc=0; API_NS=down "$R/scenarios/coredns-broken/reset.sh" || rc=$?
expect_eq "$rc" 2 "reset exits 2"
expect_eq "$(state_status)" active "state still active"
