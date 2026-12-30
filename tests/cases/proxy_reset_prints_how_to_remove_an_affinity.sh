#!/usr/bin/env bash
# Lab 10: a valid fix with another affinity is kept, but it blocks the next inject, so
# reset prints the command to remove it, and the lab can be repeated after that.
# Regression: it only said that it left it untouched.
source "$(dirname "$0")/_lib.sh"
LAB10="$R/scenarios/kube-proxy-broken"
"$LAB10/inject.sh" >/dev/null 2>&1 || fail "inject failed"
printf '%s' '{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/os","operator":"In","values":["linux"]}]}]}}}' >"$MOCK_STATE/proxy-affinity"
out="$("$LAB10/reset.sh" 2>&1)" || fail "reset failed: $out"
command="$(grep -o "kubectl -n kube-system patch daemonset kube-proxy .*" <<<"$out")" || fail "no command printed: $out"
bash -c "$command" >/dev/null || fail "the printed command fails: $command"
[[ ! -e "$MOCK_STATE/proxy-affinity" ]] || fail "the affinity is still there"
"$LAB10/reset.sh" >/dev/null 2>&1 || fail "the second reset failed"
"$LAB10/inject.sh" >/dev/null 2>&1 || fail "the lab cannot be repeated"
ok "the lab can be repeated"
