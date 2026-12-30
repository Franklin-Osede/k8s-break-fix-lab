#!/usr/bin/env bash
# Lab 7: the address nslookup prints decides, not its exit code. Regression: verify.sh
# only looked at the exit code.
source "$(dirname "$0")/_lib.sh"
V="$R/scenarios/coredns-broken/verify.sh"
seed_corefile
seed_active coredns-broken
rc=0; out="$(MOCK_NSLOOKUP=wrong "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 1 "another address is not fixed: $out"
rc=0; out="$(MOCK_NSLOOKUP=rc1 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "the right address with exit 1 is: $out"
