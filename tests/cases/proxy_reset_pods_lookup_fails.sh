#!/usr/bin/env bash
# Lab 10: without the namespace, reset waits for kube-proxy. If its pods cannot
# be read that is an error (2), not "not healthy" (1). Regression: it was 1.
source "$(dirname "$0")/_lib.sh"
LAB10="$R/scenarios/kube-proxy-broken"
"$LAB10/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rm -f "$MOCK_STATE"/ns*
rc=0; out="$(API_PROXY_PODS=down "$LAB10/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset cannot look: $out"
expect_ne "$(state_status)" recovered "state not recovered"
"$LAB10/reset.sh" >/dev/null 2>&1 || fail "the next reset failed"
expect_eq "$(state_status)" recovered "the next reset finishes the job"
