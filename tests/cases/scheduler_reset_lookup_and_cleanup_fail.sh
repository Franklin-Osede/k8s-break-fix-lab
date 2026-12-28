#!/usr/bin/env bash
# Lab 11: the manifest is restored even if the namespace cannot be read, but
# nothing is called recovered until the cleanup has finished too.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
rc=0; out="$(API_NS=down "$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "namespace lookup fails: error: $out"
expect_eq "$(scheduler_sha)" "$SCHEDULER_SHA" "the scheduler is restored all the same"
expect_eq "$(state_status)" active "state not recovered"
rc=0; out="$(MOCK_NS_DELETE_FAIL=1 "$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "namespace deletion fails: error: $out"
expect_ne "$(state_status)" recovered "state not recovered yet"
"$LAB11/reset.sh" controlplane >/dev/null 2>&1 || fail "the next reset failed"
expect_eq "$(state_status)" recovered "the next reset finishes the job"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace left"
