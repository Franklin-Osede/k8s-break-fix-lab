#!/usr/bin/env bash
# Lab 3: a failed "kubectl wait" is "not fixed" only if the test pod could be read
# and is not Ready. Regression: a lost connection was reported as NOT FIXED.
source "$(dirname "$0")/_lib.sh"
V="$R/scenarios/containerd-down/verify.sh"
export MOCK_WAIT_FAIL=1
rc=0; out="$(MOCK_POD_READ_FAIL=1 "$V" --once node01 2>&1)" || rc=$?
expect_eq "$rc" 2 "unreadable pod is an error: $out"
rc=0; out="$(MOCK_POD_STATE=Running/True "$V" --once node01 2>&1)" || rc=$?
expect_eq "$rc" 2 "a Ready pod with a failed wait is an error: $out"
rc=0; out="$(MOCK_POD_STATE=Pending/False "$V" --once node01 2>&1)" || rc=$?
expect_eq "$rc" 1 "a pod that did not start is not fixed: $out"
rc=0; out="$(MOCK_POD_STATE=Pending/ "$V" --once node01 2>&1)" || rc=$?
expect_eq "$rc" 1 "a pod with no Ready condition is not fixed: $out"
