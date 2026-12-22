#!/usr/bin/env bash
# Lab 9: if the Deployment cannot be read during reset, that is an error
# (exit 2, "Cannot read the web Deployment"), never "not the injected path,
# left untouched", which would read as a manual fix.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/readiness-probe-failing/inject.sh"
rc=0; out="$(API_DEPLOY=down "$R/scenarios/readiness-probe-failing/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset exits 2"
grep -q "Cannot read the web Deployment" <<<"$out" || fail "no read error reported: $out"
! grep -q "left untouched" <<<"$out" || fail "a failed read was reported as a manual fix: $out"
ok "the failed read is reported as an error"
expect_eq "$(cat "$MOCK_STATE/probe-path")" /healthz "Deployment not touched"
expect_ne "$(state_status)" recovered "state not recovered"
