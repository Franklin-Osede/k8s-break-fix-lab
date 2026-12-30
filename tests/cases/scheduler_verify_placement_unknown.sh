#!/usr/bin/env bash
# Lab 11: the test pod had no node at first, and then it could not be read again.
# Nobody knows if it got one: an error. Regression: NOT FIXED.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
seed_active kube-scheduler-misconfig controlplane
echo 2 >"$MOCK_STATE/web-replicas"
rc=0; out="$(MOCK_PLACEMENT_LOST=1 "$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "placement unknown: $out"
