#!/usr/bin/env bash
# Lab 9: the running web pod is Ready, but a new pod from the same template would not
# be (a file created by hand inside the container). Not fixed. Regression: accepted.
source "$(dirname "$0")/_lib.sh"
V="$R/scenarios/readiness-probe-failing/verify.sh"
seed_active readiness-probe-failing
rc=0; out="$(MOCK_FRESH_POD=notready "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 1 "only the running pod works: $out"
expect_eq "$(state_status)" active "still active"
rc=0; out="$(MOCK_FRESH_POD=unreadable "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 2 "a test pod that cannot be read is an error: $out"
rc=0; out="$(MOCK_POD_DELETE_FAIL=1 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 2 "a test pod left behind is an error: $out"
rc=0; out="$("$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "a new pod works too: $out"
expect_eq "$(find "$MOCK_STATE/pods" -type f | wc -l | tr -d ' ')" 0 "no test pod left"
