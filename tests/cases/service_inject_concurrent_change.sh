#!/usr/bin/env bash
# Labs 6 and 8: the Service changes between inject's read and its patch: the
# patch is rejected and the other change stays. Lab 6: if the selector is not
# the injected one any more, inject must not go active. Regression: inject
# overwrote the change, and went active with another selector (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
for lab in service-no-endpoints service-wrong-targetport; do
  rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$HOME/.k8s-break-fix"
  rc=0; MOCK_SVC_CONCURRENT=1 "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || rc=$?
  expect_ne "$rc" 0 "$lab: inject fails"
  expect_eq "$(cat "$MOCK_STATE/svc-selector")/$(cat "$MOCK_STATE/svc-target")" "other/9090" "$lab: the other change is kept"
  expect_ne "$(state_status)" active "$lab: state is not active"
done
rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$HOME/.k8s-break-fix"
rc=0; MOCK_SVC_DRIFT=1 "$R/scenarios/service-no-endpoints/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "a selector that is not the injected one: inject fails"
expect_ne "$(state_status)" active "and the state is not active"
