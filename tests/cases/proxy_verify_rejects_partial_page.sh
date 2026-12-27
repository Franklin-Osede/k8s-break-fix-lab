#!/usr/bin/env bash
# Lab 10: a page followed by a wget error is a failed request, not a recovery.
# Regression: verify ignored the exit code and only looked for the page text.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rm -f "$MOCK_STATE/proxy-affinity"
rc=0; out="$(MOCK_PARTIAL_PAGE=1 "$R/scenarios/kube-proxy-broken/verify.sh" --once)" || rc=$?
expect_eq "$rc" 1 "a partial page is not fixed: $out"
expect_ne "$(state_status)" recovered "state not recovered"
rc=0; "$R/scenarios/kube-proxy-broken/verify.sh" --once >/dev/null || rc=$?
expect_eq "$rc" 0 "a complete page is"
