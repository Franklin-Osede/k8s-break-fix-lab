#!/usr/bin/env bash
# Lab 10: reset removes the kube-proxy affinity only if it is exactly the one
# inject added. If someone replaced it (here: excluding node02 instead), reset
# leaves it untouched and says so.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
other='{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["node02"]}]}]}}}'
printf '%s' "$other" >"$MOCK_STATE/proxy-affinity"
out="$(VERIFY_TIMEOUT=1 "$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" || true
grep -q "not the injected one" <<<"$out" || fail "no warning: $out"
expect_eq "$(cat "$MOCK_STATE/proxy-affinity")" "$other" "the other affinity is kept"
