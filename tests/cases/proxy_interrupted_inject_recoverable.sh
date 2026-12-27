#!/usr/bin/env bash
# Lab 10: an inject interrupted after the DaemonSet change but before the
# workload exists must be recoverable: reset removes the affinity and the
# half-built namespace, waits for kube-proxy on node01, and the next inject
# starts.
source "$(dirname "$0")/_lib.sh"
rc=0; MOCK_APPLY_FAIL=1 "$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "the interrupted inject fails"
[[ -e "$MOCK_STATE/proxy-affinity" && -e "$MOCK_STATE/ns" ]] || fail "test setup: affinity and namespace should be left behind"
rc=0; out="$("$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 0 "reset succeeds: $out"
[[ ! -e "$MOCK_STATE/proxy-affinity" ]] || fail "affinity left"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "half-built namespace left"
ok "affinity and half-built namespace removed"
expect_eq "$(state_status)" recovered "state recovered"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "the next inject did not start"
"$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || fail "final reset failed"
