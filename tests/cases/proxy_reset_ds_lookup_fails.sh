#!/usr/bin/env bash
# Lab 10: if the kube-proxy DaemonSet cannot be read during reset, that is an
# error (exit 2), never "no affinity, nothing to undo".
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rc=0; out="$(API_DS=down "$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset exits 2"
grep -q "Cannot read the kube-proxy DaemonSet" <<<"$out" || fail "no read error: $out"
! grep -q "nothing to undo" <<<"$out" || fail "a failed read was reported as no affinity: $out"
[[ -e "$MOCK_STATE/proxy-affinity" ]] || fail "affinity removed"
ok "affinity untouched"
expect_ne "$(state_status)" recovered "state not recovered"
