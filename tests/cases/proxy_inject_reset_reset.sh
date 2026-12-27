#!/usr/bin/env bash
# Lab 10: inject adds the node01-excluding affinity to the kube-proxy
# DaemonSet; reset removes exactly it and the namespace; a second reset is a
# no-op.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
grep -q '"NotIn","values":\["node01"\]' "$MOCK_STATE/proxy-affinity" || fail "affinity not set: $(cat "$MOCK_STATE/proxy-affinity" 2>/dev/null)"
ok "inject set the affinity excluding node01"
expect_eq "$(state_status)" active "state active after inject"
"$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || fail "reset failed"
[[ ! -e "$MOCK_STATE/proxy-affinity" ]] || fail "affinity still there"
ok "reset removed the affinity"
[[ ! -e "$MOCK_STATE/proxy-owner" ]] || fail "ownership mark still there"
ok "reset removed the ownership mark"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace still there"
ok "namespace deleted"
rc=0; "$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "second reset is a no-op"
expect_eq "$(state_status)" recovered "state recovered"
