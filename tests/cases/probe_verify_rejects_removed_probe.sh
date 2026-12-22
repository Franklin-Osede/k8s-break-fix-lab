#!/usr/bin/env bash
# Lab 9: removing the readiness probe makes the pod Ready and http://web work,
# but it is not a fix. verify.sh must say not fixed, and name the reason.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/readiness-probe-failing/inject.sh"
rc=0; out="$(MOCK_NO_PROBE=1 VERIFY_TIMEOUT=1 "$R/scenarios/readiness-probe-failing/verify.sh")" || rc=$?
expect_eq "$rc" 1 "verify without a probe exits 1"
grep -q "no readiness probe" <<<"$out" || fail "unexpected output: $out"
ok "it says the probe was removed"
expect_ne "$(state_status)" recovered "state not recovered"
