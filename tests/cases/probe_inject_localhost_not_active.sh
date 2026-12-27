#!/usr/bin/env bash
# Lab 9: seen on the real cluster (run
# readiness-probe-failing-20261227T115938Z): "web" resolved to 127.0.0.1 and
# wget was refused there. That is a DNS answer, not a Service without ready
# endpoints. Regression: inject accepted a refusal by any address.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_WEB_LOCALHOST=1 INJECT_TIMEOUT=3 "$R/scenarios/readiness-probe-failing/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject does not accept the 127.0.0.1 refusal: $out"
grep -q "the break could not be confirmed" <<<"$out" || fail "unexpected output: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/readiness-probe-failing/reset.sh" >/dev/null 2>&1 || fail "reset failed"
