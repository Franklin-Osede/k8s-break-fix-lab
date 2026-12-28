#!/usr/bin/env bash
# Lab 11: the goal is both replicas. web scaled down to one is not fixed, three
# are fine. Regression: one was accepted (Codex, 3f3d27c).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"
echo 1 >"$MOCK_STATE/web-replicas"
rc=0; out="$("$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "one replica is not fixed: $out"
echo 3 >"$MOCK_STATE/web-replicas"
rc=0; out="$("$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "three replicas are fixed: $out"
