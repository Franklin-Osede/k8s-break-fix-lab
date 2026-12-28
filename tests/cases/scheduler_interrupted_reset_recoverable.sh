#!/usr/bin/env bash
# Lab 11: the node-side restore can be cut after ANY line; a second reset
# always finishes the job and the next inject starts.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
export MOCK_SSH_CUT_FILE="$MOCK_STATE/cut"
lines="$(sed -n "/<<'REMOTE'/,/^REMOTE\$/p" "$LAB11/reset.sh" | sed '1d' | sed '/^REMOTE$/,$d' | wc -l)"
((lines > 8)) || fail "could not count the remote script lines ($lines)"
for ((n = 1; n < lines; n++)); do
  "$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "cut after line $n: inject failed (records left?)"
  echo "$n" >"$MOCK_SSH_CUT_FILE"
  "$LAB11/reset.sh" controlplane >/dev/null 2>&1 || true
  rc=0; out="$("$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
  ((rc == 0)) || fail "cut after line $n: second reset exit $rc: $out"
  expect_eq "$(scheduler_sha)" "$SCHEDULER_SHA" "cut after line $n: original manifest"
  expect_eq "$(lab11_records)" "" "cut after line $n: no records or leftovers"
done
