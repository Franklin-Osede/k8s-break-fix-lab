#!/usr/bin/env bash
# Lab 11: the node-side script of inject can be cut after ANY line. reset must
# leave the original manifest, no records and no namespace.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
export MOCK_SSH_CUT_FILE="$MOCK_STATE/cut"
lines="$(sed -n "/<<'REMOTE'/,/^REMOTE\$/p" "$LAB11/inject.sh" | sed '1d;$d' | wc -l)"
((lines > 10)) || fail "could not count the remote script lines ($lines)"
for ((n = 1; n < lines; n++)); do
  echo "$n" >"$MOCK_SSH_CUT_FILE"
  rc=0; "$LAB11/inject.sh" controlplane >/dev/null 2>&1 || rc=$?
  ((rc != 0)) || fail "cut after line $n: inject reported success"
  rc=0; out="$("$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
  ((rc == 0)) || fail "cut after line $n: reset exit $rc: $out"
  expect_eq "$(scheduler_sha)" "$SCHEDULER_SHA" "cut after line $n: original manifest"
  expect_eq "$(lab11_records)" "" "cut after line $n: no records or leftovers"
  [[ ! -e "$MOCK_STATE/ns" ]] || fail "cut after line $n: namespace left"
done
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "full inject failed after the cut runs"
