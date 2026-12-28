#!/usr/bin/env bash
# Lab 11: the expected text from a command that failed is no evidence.
# Regression: only the text was looked at (Codex, 3f3d27c).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
for code in 1 255; do
  rc=0; out="$(MOCK_SCHEDULER_LOG_RC=$code "$LAB11/inject.sh" controlplane 2>&1)" || rc=$?
  expect_eq "$rc" 2 "exit $code: inject fails: $out"
  expect_eq "$(state_status)" failed "exit $code: state is failed, not active"
  "$LAB11/reset.sh" controlplane >/dev/null 2>&1 || fail "exit $code: reset failed"
done
