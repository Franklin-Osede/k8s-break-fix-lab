#!/usr/bin/env bash
# Lab 3 verify.sh creates a test pod in "default". It must never delete pods it
# did not create, even one named like its old fixed name
# (break-fix-runtime-check), and must remove its own test pod when it is done.
source "$(dirname "$0")/_lib.sh"
mkdir -p "$MOCK_STATE/pods"
for p in break-fix-runtime-check someone-elses-pod; do printf '' >"$MOCK_STATE/pods/$p"; done
"$R/scenarios/containerd-down/verify.sh" >/dev/null
for p in break-fix-runtime-check someone-elses-pod; do
  [[ -e "$MOCK_STATE/pods/$p" ]] || fail "verify deleted a pod it did not create: $p"
done
ok "pods the lab did not create are untouched"
left="$(find "$MOCK_STATE/pods" -name 'break-fix-runtime-check-[0-9]*' | wc -l | tr -d ' ')"
expect_eq "$left" 0 "verify removed its own test pod"
