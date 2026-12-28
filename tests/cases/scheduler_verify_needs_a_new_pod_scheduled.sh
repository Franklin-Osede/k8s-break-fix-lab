#!/usr/bin/env bash
# Lab 11: web being complete is no fix. Placing the Pending pod by hand, or a
# scheduler that is Ready but places nothing, must be "not fixed".
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
rc=0; out="$(MOCK_WEB_PLACED=1 "$LAB11/verify.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "a pod placed by hand is not a fix: $out"
sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"
# --once gives the test pod its 20 s.
rc=0; out="$(MOCK_NOT_SCHEDULED=1 "$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "Ready but placing nothing is not a fix: $out"
expect_eq "$(state_status)" active "state still active"
expect_eq "$(ls "$MOCK_STATE/pods")" "" "no test pods left"
rc=0; out="$("$LAB11/verify.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "a working scheduler is: $out"
expect_eq "$(state_status)" recovered "state recovered"
