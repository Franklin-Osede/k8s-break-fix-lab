#!/usr/bin/env bash
# Lab 10: a well-formed mark that this lab did not record proves nothing: reset
# leaves mark and affinity alone. Regression: any non-empty annotation (with a
# matching generation) counted as this lab's.
source "$(dirname "$0")/_lib.sh"
same='{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["node01"]}]}]}}}'
printf '%s' "$same" >"$MOCK_STATE/proxy-affinity"
printf '%s' "20260101T000000Z-1-1_g1" >"$MOCK_STATE/proxy-owner"
out="$(RESET_TIMEOUT=2 "$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" || true
expect_eq "$(cat "$MOCK_STATE/proxy-affinity" 2>/dev/null)" "$same" "the affinity is kept"
expect_eq "$(cat "$MOCK_STATE/proxy-owner" 2>/dev/null)" "20260101T000000Z-1-1_g1" "the unknown mark is kept"
grep -q "not the one this lab recorded" <<<"$out" || fail "no warning: $out"
