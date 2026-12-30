#!/usr/bin/env bash
# Pods are refused in a new namespace until it has its default ServiceAccount, so inject
# waits for it. Regression: on a cluster that had just started, inject stopped halfway.
source "$(dirname "$0")/_lib.sh"
INJECT="$R/scenarios/service-wrong-targetport/inject.sh"
MOCK_SA_LATE=2 "$INJECT" >/dev/null 2>&1 || fail "inject failed"
expect_eq "$(cat "$MOCK_STATE/sa-reads")" 3 "it asked until the account was there"
"$R/scenarios/service-wrong-targetport/reset.sh" >/dev/null 2>&1 || fail "reset failed"
rc=0; out="$(MOCK_SA_LATE=99 SERVICEACCOUNT_TIMEOUT=1 "$INJECT" 2>&1)" || rc=$?
expect_eq "$rc" 2 "it gives up in the end"
grep -q "no default ServiceAccount" <<<"$out" || fail "another reason: $out"
expect_eq "$(state_status)" failed "a reset can clean up"
