#!/usr/bin/env bash
# Labs 3 and 5: the record of verify's test pods cannot be read, or has a line
# that is not an id. verify must stop and keep it. Regression: the record was
# deleted, so the pods it named were forgotten; and a NUL byte turned a corrupt
# id into the id of somebody else's pods (found by Codex's review of ec82645).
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
  # A NUL byte: Bash drops it, and "12<NUL>3-4-5" became the id of other pods.
  # A valid first line must not be acted on either.
  mkdir -p "$MOCK_STATE/pods"
  printf '123-4-5' >"$MOCK_STATE/pods/theirs"; printf '7-7-7' >"$MOCK_STATE/pods/first-line"
  printf '7-7-7\n12\0003-4-5\n' >"$rec"; before="$(sha256sum <"$rec")"
  rc=0; "$R/scenarios/$lab/verify.sh" --once >/dev/null 2>&1 || rc=$?
  expect_eq "$rc" 2 "$lab: NUL byte: verify stops"
  [[ -e "$MOCK_STATE/pods/theirs" ]] || fail "$lab: a corrupt id deleted somebody else's pod"
  [[ -e "$MOCK_STATE/pods/first-line" ]] || fail "$lab: acted on part of an invalid record"
  expect_eq "$(sha256sum <"$rec")" "$before" "$lab: NUL byte: nothing deleted, record kept"
  rm -f "$rec" "$MOCK_STATE"/pods/*
done
