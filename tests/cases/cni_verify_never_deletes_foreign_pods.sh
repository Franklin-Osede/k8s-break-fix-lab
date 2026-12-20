#!/usr/bin/env bash
# Lab 5 verify.sh creates probe pods in "default". It must never delete pods it
# did not create, even ones named like its old fixed probe names, and must
# remove its own probes when it is done.
source "$(dirname "$0")/_lib.sh"
mkdir -p "$MOCK_STATE/pods"
for p in break-fix-net-a break-fix-net-b someone-elses-pod; do printf '' >"$MOCK_STATE/pods/$p"; done
"$R/scenarios/cni-cross-node/verify.sh" >/dev/null
for p in break-fix-net-a break-fix-net-b someone-elses-pod; do
  [[ -e "$MOCK_STATE/pods/$p" ]] || fail "verify deleted a pod it did not create: $p"
done
ok "pods the lab did not create are untouched"
left="$(find "$MOCK_STATE/pods" -name 'break-fix-net-*-[0-9]*' | wc -l | tr -d ' ')"
expect_eq "$left" 0 "verify removed its own probe pods"
