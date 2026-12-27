#!/usr/bin/env bash
# Lab 9: seen on the real cluster (run
# readiness-probe-failing-20261227T113617Z): during the Recreate rollout the
# Service has no endpoint, so the client is refused while the new web pod is
# still ContainerCreating. That refusal is not the break (a Running pod that is
# not Ready): inject must wait. Regression: inject marked the scenario active
# on the refusal alone, and the opening symptom then failed.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_WEB_STARTING=1 INJECT_TIMEOUT=3 "$R/scenarios/readiness-probe-failing/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject does not accept a refusal while the pod is starting: $out"
grep -q "the break could not be confirmed" <<<"$out" || fail "unexpected output: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/readiness-probe-failing/reset.sh" >/dev/null 2>&1 || fail "reset failed"
rc=0; "$R/scenarios/readiness-probe-failing/inject.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "once the new pod runs, inject completes"
expect_eq "$(state_status)" active "state active"
