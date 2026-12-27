#!/usr/bin/env bash
# Lab 10: seen on the real cluster (run kube-proxy-broken-20261227T094129Z):
# right after the Service is created, "web" can resolve to 127.0.0.1 (the
# upstream DNS answer for the bare name), so wget gets "can't connect to
# remote host (127.0.0.1): Connection refused". That is not the break this
# scenario makes (no rule for the ClusterIP -> timeout): inject must not mark
# the scenario active on it. Regression: inject accepted any wget connection
# error as evidence.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_WEB_LOCALHOST=1 INJECT_TIMEOUT=3 "$R/scenarios/kube-proxy-broken/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject does not accept the 127.0.0.1 refusal: $out"
grep -q "Could not confirm the break" <<<"$out" || fail "unexpected output: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || fail "reset failed"
rc=0; "$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "once web times out like the ClusterIP, inject completes"
expect_eq "$(state_status)" active "state active"
"$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || fail "final reset failed"
