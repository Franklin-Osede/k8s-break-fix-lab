#!/usr/bin/env bash
# Lab 11: a scheduler that fails for another reason is not this injection, so
# inject must not go active.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
rc=0; out="$(MOCK_SCHEDULER_LOG='bind: address already in use' "$LAB11/inject.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "inject fails without the evidence: $out"
expect_eq "$(state_status)" failed "state is failed, not active"
[[ ! -e "$MOCK_STATE/web-replicas" ]] || fail "web was scaled without evidence of the break"
"$LAB11/reset.sh" controlplane >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(scheduler_sha)" "$SCHEDULER_SHA" "reset restored the manifest"
