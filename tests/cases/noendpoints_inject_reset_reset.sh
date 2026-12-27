#!/usr/bin/env bash
# Lab 6: inject changes the selector; reset puts it back and removes the
# namespace; a second reset is a no-op.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/service-no-endpoints/inject.sh" >/dev/null 2>&1 || fail "inject failed"
expect_eq "$(cat "$MOCK_STATE/svc-selector")" webapp "inject set the selector app=webapp"
expect_eq "$(state_status)" active "state active"
"$R/scenarios/service-no-endpoints/reset.sh" >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(cat "$MOCK_STATE/svc-selector")" web "reset restored app=web"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace still there"
rc=0; "$R/scenarios/service-no-endpoints/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "second reset is a no-op"
expect_eq "$(state_status)" recovered "state recovered"
