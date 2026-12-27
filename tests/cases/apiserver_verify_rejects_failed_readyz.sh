#!/usr/bin/env bash
# Lab 4: /readyz prints ok but kubectl exits 1. That is not a healthy API
# server. Regression: verify only looked at the text (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_READYZ_FAIL=1 "$R/scenarios/kube-apiserver-misconfig/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "not fixed: $out"
