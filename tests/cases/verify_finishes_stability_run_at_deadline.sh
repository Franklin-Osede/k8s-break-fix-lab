#!/usr/bin/env bash
# Regression (found by this suite as a flaky failure): verify.sh needs two
# passing checks in a row. If the first pass landed right at the deadline, it
# gave up and printed "NOT FIXED" while every check said ok. With
# VERIFY_TIMEOUT=0 and a healthy cluster the old code fails every time.
source "$(dirname "$0")/_lib.sh"
seed_corefile
scenario_label_of coredns-broken >"$MOCK_STATE/ns"
# The record inject.sh would have left (uid-ns-1 is the fake kubectl's default).
mkdir -p "$HOME/.k8s-break-fix"; echo uid-ns-1 >"$HOME/.k8s-break-fix/namespace-uid"
rc=0; VERIFY_TIMEOUT=0 "$R/scenarios/coredns-broken/verify.sh" || rc=$?
expect_eq "$rc" 0 "healthy cluster is RECOVERED even when the first pass is at the deadline"
