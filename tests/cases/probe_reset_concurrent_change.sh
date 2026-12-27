#!/usr/bin/env bash
# Lab 9: like probe_concurrent_change, for reset alone: a manual repair to
# /index.html made after reset's read must stay. Regression: reset wrote / over it
# (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
lab="$R/scenarios/readiness-probe-failing"
"$lab/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rc=0; MOCK_DEPLOY_CONCURRENT=1 "$lab/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$(cat "$MOCK_STATE/probe-path")" /index.html "reset keeps the manual repair"
expect_eq "$rc" 2 "reset stops with an error"
"$lab/reset.sh" >/dev/null 2>&1 || fail "the next reset failed"
expect_eq "$(cat "$MOCK_STATE/probe-path")" /index.html "the next reset accepts it"
expect_eq "$(state_status)" recovered "state recovered"
