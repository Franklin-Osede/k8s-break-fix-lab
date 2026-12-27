#!/usr/bin/env bash
# Labs 9 and 10 (lib.sh service_resolves_everywhere): a CoreDNS pod without an
# IP could not be asked, so the name is not known to resolve everywhere.
# Regression: such a pod was skipped silently.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_DNS_NO_IP=1 INJECT_TIMEOUT=3 "$R/scenarios/readiness-probe-failing/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject waits for the CoreDNS pod without an IP: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/readiness-probe-failing/reset.sh" >/dev/null 2>&1 || fail "reset failed"
rc=0; "$R/scenarios/readiness-probe-failing/inject.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "once it has one, inject completes"
