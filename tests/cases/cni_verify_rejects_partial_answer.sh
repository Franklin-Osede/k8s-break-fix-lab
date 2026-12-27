#!/usr/bin/env bash
# Lab 5: a test pod prints ok but kubectl exec fails: that is not working
# traffic. Regression: verify only looked at the text (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_PARTIAL_OK=1 "$R/scenarios/cni-cross-node/verify.sh" --once 2>&1)" || rc=$?
expect_eq "$rc" 1 "a partial answer is not fixed: $out"
rc=0; "$R/scenarios/cni-cross-node/verify.sh" --once >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "a complete one is"
