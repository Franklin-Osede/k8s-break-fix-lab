#!/usr/bin/env bash
# Lab 9: inject points the readiness probe at /healthz; reset puts / back and
# removes the namespace; a second reset is a no-op.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/readiness-probe-failing/inject.sh"
expect_eq "$(cat "$MOCK_STATE/probe-path")" /healthz "inject set the probe path to /healthz"
expect_eq "$(state_status)" active "state active after inject"
"$R/scenarios/readiness-probe-failing/reset.sh"
expect_eq "$(cat "$MOCK_STATE/probe-path")" / "reset restored the probe path"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace still there"
ok "namespace deleted"
rc=0; "$R/scenarios/readiness-probe-failing/reset.sh" || rc=$?
expect_eq "$rc" 0 "second reset is a no-op"
expect_eq "$(state_status)" recovered "state recovered"
