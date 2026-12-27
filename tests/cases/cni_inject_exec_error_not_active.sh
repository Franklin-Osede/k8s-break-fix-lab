#!/usr/bin/env bash
# Lab 5: a kubectl exec / API error after the change is not evidence of the
# break: inject must fail and not mark the scenario active. Regression: any
# failure of the client's request counted as the break.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
rc=0; out="$(MOCK_EXEC_DOWN_AFTER_BREAK=1 "$R/scenarios/cni-cross-node/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject fails: $out"
grep -q "Baseline OK" <<<"$out" || fail "test setup: the baseline should pass: $out"
grep -q "could not be confirmed" <<<"$out" || fail "unexpected output: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/cni-cross-node/reset.sh" >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(state_status)" recovered "a reset recovers"
rc=0; "$R/scenarios/cni-cross-node/inject.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "with exec working, inject completes"
expect_eq "$(state_status)" active "state active"
