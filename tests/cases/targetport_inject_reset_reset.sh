#!/usr/bin/env bash
# Lab 8: inject sends the Service to port 8080; reset puts 80 back and removes
# the namespace; a second reset is a no-op.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/service-wrong-targetport/inject.sh"
expect_eq "$(cat "$MOCK_STATE/svc-target")" 8080 "inject set targetPort 8080"
"$R/scenarios/service-wrong-targetport/reset.sh"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace still there"
ok "namespace deleted"
rc=0; "$R/scenarios/service-wrong-targetport/reset.sh" || rc=$?
expect_eq "$rc" 0 "second reset is a no-op"
expect_eq "$(state_status)" recovered "state recovered"
