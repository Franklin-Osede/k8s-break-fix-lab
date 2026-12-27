#!/usr/bin/env bash
# Labs 3 and 5: deleting verify's test pods fails. verify must not report
# recovered, and the next reset must delete those pods. Regression: the error was
# ignored and their id was forgotten, so they stayed for ever (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
for lab in containerd-down cni-cross-node; do
  printf 'scenario=%s\nnode=node01\ntimestamp=x\nstatus=active\n' "$lab" >"$HOME/state.tmp"
  mkdir -p "$HOME/.k8s-break-fix"; mv "$HOME/state.tmp" "$STATE_FILE"
  mkdir -p "$MOCK_STATE/pods"; printf '' >"$MOCK_STATE/pods/someone-elses-pod"
  rc=0; out="$(MOCK_POD_DELETE_FAIL=1 "$R/scenarios/$lab/verify.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: verify reports the failed cleanup: $out"
  expect_eq "$(state_status)" active "$lab: state not recovered"
  [[ -n "$(find "$MOCK_STATE/pods" -name 'break-fix-*')" ]] || fail "$lab: test setup: pods should be left"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
  expect_eq "$(find "$MOCK_STATE/pods" -name 'break-fix-*' | wc -l | tr -d ' ')" 0 "$lab: the next reset deletes them"
  [[ -e "$MOCK_STATE/pods/someone-elses-pod" ]] || fail "$lab: deleted somebody else's pod"
  expect_eq "$(state_status)" recovered "$lab: state recovered"
done
