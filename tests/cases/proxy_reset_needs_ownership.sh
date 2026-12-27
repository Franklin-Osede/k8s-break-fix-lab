#!/usr/bin/env bash
# Lab 10: reset removes the kube-proxy affinity only if the DaemonSet
# carries this lab's ownership mark. An identical affinity that somebody else configured (no inject,
# no ownership mark) is left untouched. Regression: reset removed any
# affinity equal to the injected one.
source "$(dirname "$0")/_lib.sh"
same='{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["node01"]}]}]}}}'
printf '%s' "$same" >"$MOCK_STATE/proxy-affinity"
out="$(RESET_TIMEOUT=2 "$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" || true
grep -q "not this lab's ownership mark" <<<"$out" || fail "no ownership warning: $out"
expect_eq "$(cat "$MOCK_STATE/proxy-affinity" 2>/dev/null)" "$same" "the affinity somebody else configured is kept"
