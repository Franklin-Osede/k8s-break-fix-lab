#!/usr/bin/env bash
# Lab 3: without crictl on the node the runtime cannot be checked, which is an error.
# Regression: it counted as a runtime that does not answer, so no fix was accepted.
source "$(dirname "$0")/_lib.sh"
seed_active containerd-down
rc=0; out="$(MOCK_CRI=no-crictl "$R/scenarios/containerd-down/verify.sh" --once 2>&1)" || rc=$?
expect_eq "$rc" 2 "no verdict: $out"
grep -q "crictl is not installed on node01" <<<"$out" || fail "another reason: $out"
