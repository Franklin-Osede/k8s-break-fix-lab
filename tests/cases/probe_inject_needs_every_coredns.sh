#!/usr/bin/env bash
# Lab 9: while one CoreDNS pod does not know the Service name yet, "web" can
# resolve to 127.0.0.1 on the next lookup, so inject must wait for all of them.
# Regression: inject went active after one good lookup.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_DNS_STALE=1 INJECT_TIMEOUT=3 "$R/scenarios/readiness-probe-failing/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject waits for every CoreDNS pod: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/readiness-probe-failing/reset.sh" >/dev/null 2>&1 || fail "reset failed"
rc=0; "$R/scenarios/readiness-probe-failing/inject.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "once all of them resolve it, inject completes"
