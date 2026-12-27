#!/usr/bin/env bash
# Lab 6: if the Service cannot be read during reset, that is an error (exit 2),
# never "not the injected selector, left untouched". Regression: the read error
# was silenced.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/service-no-endpoints/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rc=0; out="$(API_SVC=down "$R/scenarios/service-no-endpoints/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset exits 2: $out"
grep -q "Cannot read the web Service" <<<"$out" || fail "no read error: $out"
expect_eq "$(cat "$MOCK_STATE/svc-selector")" webapp "Service not touched"
expect_ne "$(state_status)" recovered "state not recovered"
