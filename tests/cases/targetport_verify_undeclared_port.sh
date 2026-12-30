#!/usr/bin/env bash
# Lab 8: a numeric targetPort works whatever ports the container declares, so it is a
# valid fix if a new pod serves the page on it. A port only the running pod listens on
# is not. Regression: the first was refused with "would not hold for new web pods".
source "$(dirname "$0")/_lib.sh"
V="$R/scenarios/service-wrong-targetport/verify.sh"
pods_left() { find "$MOCK_STATE/pods" -type f | wc -l | tr -d ' '; }
seed_active service-wrong-targetport
rc=0; out="$(MOCK_DECLARED_PORT=8080 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "80 works although 8080 is declared: $out"
expect_eq "$(pods_left)" 0 "test pod deleted"
echo 9090 >"$MOCK_STATE/svc-target"
for declared in 80 8080; do
  seed_active service-wrong-targetport
  rc=0; out="$(MOCK_LIVE_PORT=9090 MOCK_DECLARED_PORT=$declared "$V" --once 2>&1)" || rc=$?
  expect_eq "$rc" 1 "only the running pod listens there: $out"
  grep -q "would not hold for new web pods" <<<"$out" || fail "another reason: $out"
  expect_eq "$(state_status)" active "still active"
done
rm "$MOCK_STATE/svc-target"
rc=0; out="$(MOCK_DECLARED_PORT=8080 MOCK_FRESH_POD=unreadable "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 2 "a test pod that cannot be read is no verdict: $out"
rc=0; MOCK_DECLARED_PORT=8080 MOCK_POD_DELETE_FAIL=1 "$V" --once >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 2 "not recovered while the test pod is left"
rc=0; out="$(MOCK_DECLARED_PORT=8080 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "the next check cleans it up: $out"
expect_eq "$(pods_left)" 0 "nothing left"
