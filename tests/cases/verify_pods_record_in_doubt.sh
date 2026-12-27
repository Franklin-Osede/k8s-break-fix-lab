#!/usr/bin/env bash
# Labs 3 and 5: the record of verify's test pods cannot be read, or has a line
# that is not an id. verify must stop and keep it. Regression: the record was
# deleted, so the pods it named were forgotten.
source "$(dirname "$0")/_lib.sh"
rec="$HOME/.k8s-break-fix/verify-pods"; mkdir -p "$HOME/.k8s-break-fix"
for lab in containerd-down cni-cross-node; do
  mkdir "$rec"   # exists, but cannot be read as a file
  rc=0; "$R/scenarios/$lab/verify.sh" --once >/dev/null 2>&1 || rc=$?
  expect_eq "$rc" 2 "$lab: unreadable record: verify stops"
  [[ -e "$rec" ]] || fail "$lab: record lost"
  rmdir "$rec"
  echo "not-an-id" >"$rec"
  rc=0; "$R/scenarios/$lab/verify.sh" --once >/dev/null 2>&1 || rc=$?
  expect_eq "$rc" 2 "$lab: malformed record: verify stops"
  grep -qx "not-an-id" "$rec" || fail "$lab: the malformed line was dropped"
  ok "$lab: the record is kept"
  rm -f "$rec"
done
