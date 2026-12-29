#!/usr/bin/env bash
# Labs 6, 8, 9 and 10: while kubectl exec itself fails, verify cannot know if the
# Service works, so it must answer 2 (error). Regression: it said "NOT FIXED".
source "$(dirname "$0")/_lib.sh"
for lab in service-no-endpoints service-wrong-targetport readiness-probe-failing kube-proxy-broken; do
  "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
  rc=0; out="$(MOCK_EXEC_DOWN=1 "$R/scenarios/$lab/verify.sh" --once 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: exec down is an error: $out"
  grep -q "NOT FIXED" <<<"$out" && fail "$lab: it still gives a verdict: $out"
  rc=0; out="$("$R/scenarios/$lab/verify.sh" --once 2>&1)" || rc=$?
  expect_eq "$rc" 1 "$lab: with exec working, the break is not fixed: $out"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
done
