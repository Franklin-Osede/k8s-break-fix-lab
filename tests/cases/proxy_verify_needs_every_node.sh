#!/usr/bin/env bash
# Lab 10: moving the exclusion to another node makes http://web work from
# node01, but it is not a fix: kube-proxy must run on every node. verify.sh
# must say not fixed. Also checks --once answers at once while broken.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
start=$SECONDS
rc=0; out="$(VERIFY_TIMEOUT=30 "$R/scenarios/kube-proxy-broken/verify.sh" --once)" || rc=$?
expect_eq "$rc" 1 "--once reports not fixed: $out"
((SECONDS - start < 10)) || fail "--once waited $((SECONDS - start))s"
ok "--once answered without waiting"
printf '%s' '{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["node02"]}]}]}}}' >"$MOCK_STATE/proxy-affinity"
rc=0; out="$(VERIFY_TIMEOUT=1 "$R/scenarios/kube-proxy-broken/verify.sh")" || rc=$?
expect_eq "$rc" 1 "kube-proxy missing on another node is not fixed: $out"
grep -q "does not hold on every node" <<<"$out" || fail "unexpected output: $out"
ok "it reports the node kube-proxy still misses"
rm -f "$MOCK_STATE/proxy-affinity"
rc=0; "$R/scenarios/kube-proxy-broken/verify.sh" --once >/dev/null || rc=$?
expect_eq "$rc" 0 "without the affinity it is fixed"
