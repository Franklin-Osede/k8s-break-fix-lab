#!/usr/bin/env bash
# Lab 11: a failed read of the scheduler is exit 2, never "not fixed" (1). One
# failed read while waiting is retried. Regression: both were 1 (Codex, 3f3d27c).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"
rc=0; out="$(API_SCHED=down "$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "verify --once cannot look: $out"
rc=0; out="$(API_SCHED=down "$LAB11/verify.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "verify cannot look: $out"
rc=0; out="$(API_SCHED=down "$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset cannot look: $out"
[[ -e "$MOCK_STATE/ns" ]] || fail "namespace deleted without a check"
expect_eq "$(state_status)" active "state untouched"
rm -f "$MOCK_STATE/sched-read"
rc=0; out="$(API_SCHED=once "$LAB11/verify.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "one failed read is retried: $out"
