#!/usr/bin/env bash
# Lab 11: somebody replaces web by another Deployment, also with one replica,
# before the patch. It must not be scaled. Regression: only the replica count was
# tested (Codex, 3f3d27c).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
rc=0; out="$(MOCK_WEB_REPLACED=1 "$LAB11/inject.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "inject stops: $out"
[[ ! -e "$MOCK_STATE/web-replicas" ]] || fail "scaled a Deployment this lab did not create"
expect_eq "$(state_status)" failed "state is failed, not active"
"$LAB11/reset.sh" controlplane >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(scheduler_sha)" "$SCHEDULER_SHA" "manifest restored"
