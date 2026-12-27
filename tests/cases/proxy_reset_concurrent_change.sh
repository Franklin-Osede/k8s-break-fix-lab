#!/usr/bin/env bash
# Lab 10: if the affinity changes between reset's read and its patch (here the
# read still shows the injected affinity, but somebody already replaced it),
# the patch ("test" on the exact injected affinity) is rejected and the other
# affinity is left untouched. Regression: reset removed the affinity blindly.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
injected="$(cat "$MOCK_STATE/proxy-affinity")"
other='{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["node02"]}]}]}}}'
printf '%s' "$other" >"$MOCK_STATE/proxy-affinity"
rc=0; out="$(MOCK_AFF_STALE_READ="$injected" "$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset stops with an error: $out"
grep -q "did the DaemonSet change since it was read" <<<"$out" || fail "unexpected output: $out"
expect_eq "$(cat "$MOCK_STATE/proxy-affinity")" "$other" "the concurrent change is kept"
