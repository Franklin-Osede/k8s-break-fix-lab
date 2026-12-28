#!/usr/bin/env bash
# Labs 6, 8 and 9: somebody replaces web by another object with the same spec
# before the patch. It must not be changed. Regression: only the spec (and a
# resourceVersion read just before) was tested (same as Lab 11).
source "$(dirname "$0")/_lib.sh"
for lab in service-no-endpoints:svc-selector service-wrong-targetport:svc-target readiness-probe-failing:probe-path; do
  file="${lab#*:}"; lab="${lab%:*}"
  rc=0; out="$(MOCK_WEB_REPLACED=1 "$R/scenarios/$lab/inject.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: inject stops: $out"
  grep -q "Could not patch" <<<"$out" || fail "$lab: stopped for another reason: $out"
  [[ ! -e "$MOCK_STATE/$file" ]] || fail "$lab: changed an object this lab did not create"
  expect_eq "$(state_status)" failed "$lab: state is failed, not active"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
done
