#!/usr/bin/env bash
# Lab 10: inject only adds an affinity to a kube-proxy DaemonSet that has none,
# so reset can always remove exactly what was added. With an affinity already
# there, inject refuses and changes nothing.
source "$(dirname "$0")/_lib.sh"
foreign='{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"example.com/pool","operator":"In","values":["a"]}]}]}}}'
printf '%s' "$foreign" >"$MOCK_STATE/proxy-affinity"
rc=0; out="$("$R/scenarios/kube-proxy-broken/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject refuses"
grep -q "already has an affinity" <<<"$out" || fail "unexpected output: $out"
expect_eq "$(cat "$MOCK_STATE/proxy-affinity")" "$foreign" "affinity unchanged"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace created"
expect_ne "$(state_status)" active "no injection recorded"
