#!/usr/bin/env bash
# Lab 9: somebody changes the probe path to /index.html right before a patch of
# inject, reset or the drill. Each patch tests the value it read, so it is
# rejected and the change stays. Regression: all three overwrote it (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
lab="$R/scenarios/readiness-probe-failing"
rc=0; MOCK_DEPLOY_CONCURRENT=1 "$lab/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "inject fails"
expect_eq "$(cat "$MOCK_STATE/probe-path")" /index.html "inject keeps the change"
"$lab/reset.sh" >/dev/null 2>&1 || fail "cleanup failed"
rm -f "$MOCK_STATE/probe-path"
"$lab/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rc=0; MOCK_DEPLOY_CONCURRENT=1 "$lab/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 2 "reset stops with an error"
expect_eq "$(cat "$MOCK_STATE/probe-path")" /index.html "reset keeps the change"
