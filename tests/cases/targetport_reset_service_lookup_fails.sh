#!/usr/bin/env bash
# Lab 8: if the Service cannot be read during reset, that is an error (exit 2),
# never "not the injected port, left untouched".
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/service-wrong-targetport/inject.sh"
rc=0; API_SVC=down "$R/scenarios/service-wrong-targetport/reset.sh" || rc=$?
expect_eq "$rc" 2 "reset exits 2"
expect_eq "$(cat "$MOCK_STATE/svc-target")" 8080 "Service not touched"
expect_ne "$(state_status)" recovered "state not recovered"
