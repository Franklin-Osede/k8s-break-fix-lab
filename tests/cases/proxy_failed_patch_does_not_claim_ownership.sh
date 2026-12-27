#!/usr/bin/env bash
# Lab 10: a patch the API rejects must not claim ownership. inject fails on a
# concurrent change; later somebody else sets an affinity identical to the
# injected one; reset must leave it alone. Regression: inject wrote a local
# ownership record BEFORE the patch, so reset removed somebody else's affinity.
source "$(dirname "$0")/_lib.sh"
rc=0; MOCK_DS_CONCURRENT=1 "$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "inject fails when its patch is rejected"
[[ ! -e "$MOCK_STATE/proxy-affinity" ]] || fail "test setup: the patch was applied"
same='{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["node01"]}]}]}}}'
printf '%s' "$same" >"$MOCK_STATE/proxy-affinity"
out="$(RESET_TIMEOUT=2 "$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" || true
expect_eq "$(cat "$MOCK_STATE/proxy-affinity" 2>/dev/null)" "$same" "the identical affinity somebody else set is kept"
grep -q "left untouched" <<<"$out" || fail "no warning: $out"
expect_ne "$(state_status)" recovered "state not recovered"
