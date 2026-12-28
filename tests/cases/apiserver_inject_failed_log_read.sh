#!/usr/bin/env bash
# Lab 4: the expected text from a command that failed is no evidence.
# Regression: only the text was looked at (same as Lab 11).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=6
seed_apiserver_manifest
LAB4="$R/scenarios/kube-apiserver-misconfig"
sha() { sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}'; }
for code in 1 255; do
  rc=0; out="$(MOCK_APISERVER_LOG_RC=$code "$LAB4/inject.sh" controlplane 2>&1)" || rc=$?
  expect_eq "$rc" 2 "exit $code: inject fails: $out"
  expect_eq "$(state_status)" failed "exit $code: state is failed, not active"
  "$LAB4/reset.sh" controlplane >/dev/null 2>&1 || fail "exit $code: reset failed"
  expect_eq "$(sha)" "$APISERVER_SHA" "exit $code: manifest restored"
done
