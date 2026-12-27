#!/usr/bin/env bash
# Lab 10: if the kube-proxy DaemonSet changes between inject's read and its
# patch, the patch (JSON Patch "test" on the resourceVersion) is rejected:
# nothing is overwritten, the injection is not active, and reset recovers.
# Regression: inject patched without checking, overwriting concurrent changes.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_DS_CONCURRENT=1 "$R/scenarios/kube-proxy-broken/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject fails: $out"
grep -q "did it change since it was read" <<<"$out" || fail "unexpected output: $out"
[[ ! -e "$MOCK_STATE/proxy-affinity" ]] || fail "affinity added despite the concurrent change"
ok "DaemonSet not changed"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(state_status)" recovered "reset recovers"
[[ ! -e "$HOME/.k8s-break-fix/kube-proxy-broken-affinity" ]] || fail "ownership record left"
ok "ownership record removed"
