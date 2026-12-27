#!/usr/bin/env bash
# Labs 6 and 8: the Service changes between reset's read and its patch. The
# patch tests the injected value, so it is rejected and the other change stays.
# Regression: reset overwrote it.
source "$(dirname "$0")/_lib.sh"
for lab in service-no-endpoints service-wrong-targetport; do
  rm -f "$MOCK_STATE/svc-selector" "$MOCK_STATE/svc-target" "$MOCK_STATE/ns" "$STATE_FILE"
  "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
  rc=0; out="$(MOCK_SVC_CONCURRENT=1 "$R/scenarios/$lab/reset.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: reset stops with an error: $out"
  expect_eq "$(cat "$MOCK_STATE/svc-selector")/$(cat "$MOCK_STATE/svc-target")" "other/9090" "$lab: the other change is kept"
  expect_ne "$(state_status)" recovered "$lab: state not recovered"
done
