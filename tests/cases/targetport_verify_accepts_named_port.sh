#!/usr/bin/env bash
# Lab 8: a targetPort given by the container port's name is a valid fix. A name
# the Deployment does not declare is not. Regression: only the number passed.
source "$(dirname "$0")/_lib.sh"
export MOCK_PORT_NAME=http
"$R/scenarios/service-wrong-targetport/inject.sh" >/dev/null 2>&1 || fail "inject failed"
printf 'http' >"$MOCK_STATE/svc-target"
rc=0; out="$("$R/scenarios/service-wrong-targetport/verify.sh" --once)" || rc=$?
expect_eq "$rc" 0 "targetPort http is fixed: $out"
printf 'metrics' >"$MOCK_STATE/svc-target"
rc=0; out="$("$R/scenarios/service-wrong-targetport/verify.sh" --once)" || rc=$?
expect_eq "$rc" 1 "an undeclared name is not: $out"
