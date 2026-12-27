#!/usr/bin/env bash
# Labs 1 and 3: the node is NotReady, but the service inject stopped is running
# again: another cause, so inject must not go active. Regression: NotReady alone
# was enough.
source "$(dirname "$0")/_lib.sh"
for lab in kubelet-down containerd-down; do
  rm -f "$STATE_FILE" "$MOCK_STATE/service-stopped"
  rc=0; MOCK_SERVICE_RESTARTED=1 "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || rc=$?
  expect_ne "$rc" 0 "$lab: inject fails"
  expect_ne "$(state_status)" active "$lab: state is not active"
  rm -f "$STATE_FILE" "$MOCK_STATE/service-stopped"
  "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
  expect_eq "$(state_status)" active "$lab: active with the service stopped"
done
