#!/usr/bin/env bash
# Labs 3 and 4: without permission to look, verify.sh answers 2. Regression: it said
# NOT FIXED.
source "$(dirname "$0")/_lib.sh"
export VERIFY_STABLE=0
rc=0; out="$(MOCK_CRI=no-sudo "$R/scenarios/containerd-down/verify.sh" --once 2>&1)" || rc=$?
expect_eq "$rc" 2 "Lab 3, no sudo on the node: $out"
for once in --once ""; do
  # shellcheck disable=SC2086  # empty means no argument
  rc=0; out="$(MOCK_NODES_FORBIDDEN=1 "$R/scenarios/kube-apiserver-misconfig/verify.sh" $once controlplane 2>&1)" || rc=$?
  expect_eq "$rc" 2 "Lab 4, listing nodes is forbidden ($once): $out"
done
