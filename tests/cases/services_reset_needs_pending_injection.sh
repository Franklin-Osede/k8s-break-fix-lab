#!/usr/bin/env bash
# Labs 1 and 3: reset starts the kubelet / containerd only while this scenario's
# injection is pending. A service somebody else stopped is not ours to start.
# Regression: reset started it with no injection recorded.
source "$(dirname "$0")/_lib.sh"
for lab in kubelet-down containerd-down; do
  rm -f "$STATE_FILE" "$MOCK_STATE/service-started"
  VERIFY_TIMEOUT=0 "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || true
  [[ ! -e "$MOCK_STATE/service-started" ]] || fail "$lab: started a service without a pending injection"
  ok "$lab: nothing started without an injection"
  printf 'scenario=%s\nnode=node01\ntimestamp=x\nstatus=active\n' "$lab" >"$STATE_FILE"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
  [[ -e "$MOCK_STATE/service-started" ]] || fail "$lab: did not start the service of a pending injection"
  expect_eq "$(state_status)" recovered "$lab: a pending injection is undone"
done
