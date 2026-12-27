#!/usr/bin/env bash
# Every verify.sh (and random.sh check) takes the lab lock before it looks at
# the cluster. Regression: a verify started before a reset and a new inject of
# the same scenario could finish later and mark the NEW injection recovered.
source "$(dirname "$0")/_lib.sh"
mkdir -p "$HOME/.k8s-break-fix"
exec 8>"$HOME/.k8s-break-fix/lock"
flock -n 8 || fail "test setup: could not take the lock"
for v in "$R"/scenarios/*/verify.sh; do
  lab="$(basename "$(dirname "$v")")"
  printf 'scenario=%s\nnode=node01\ntimestamp=x\nstatus=active\n' "$lab" >"$STATE_FILE"
  rc=0; out="$("$v" --once node01 8>&- 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: verify refuses while another operation runs"
  grep -q "Another lab operation is running" <<<"$out" || fail "$lab: unexpected output: $out"
  expect_eq "$(state_status)" active "$lab: state untouched"
done
rc=0; "$R/scripts/random.sh" check 8>&- >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 2 "random.sh check refuses too"
