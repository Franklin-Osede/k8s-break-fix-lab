#!/usr/bin/env bash
# Lab 10: inject marks the scenario active only on positive evidence (the web
# pod answers directly and wget fails through the Service). A kubectl exec /
# API error is not evidence: inject fails and the state is not active.
source "$(dirname "$0")/_lib.sh"
rc=0; MOCK_EXEC_DOWN=1 INJECT_TIMEOUT=3 "$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "inject fails when the break cannot be confirmed"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(state_status)" recovered "a reset recovers afterwards"
