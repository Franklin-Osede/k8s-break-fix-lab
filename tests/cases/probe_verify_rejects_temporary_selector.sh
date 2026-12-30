#!/usr/bin/env bash
# Lab 9: a Service selector that only the running pod matches is not a fix.
# Regression: it was accepted if the probe was right.
source "$(dirname "$0")/_lib.sh"
seed_active readiness-probe-failing
rc=0; out="$(MOCK_EXTRA_SELECTOR=temporary=yes "$R/scenarios/readiness-probe-failing/verify.sh" --once 2>&1)" || rc=$?
expect_eq "$rc" 1 "a label only the running pod has: $out"
grep -q "would not match the Service" <<<"$out" || fail "another reason: $out"
expect_eq "$(state_status)" active "still active"
