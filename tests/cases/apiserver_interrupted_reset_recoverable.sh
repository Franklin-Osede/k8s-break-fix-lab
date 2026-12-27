#!/usr/bin/env bash
# Lab 4: reset.sh can also be interrupted after any line of its node-side
# script. A second reset must always finish the job: original manifest, no
# records, and the next inject must start.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=6 MOCK_SSH_CUT_FILE="$MOCK_STATE/cut"
seed_apiserver_manifest
inject="$R/scenarios/kube-apiserver-misconfig/inject.sh"
reset="$R/scenarios/kube-apiserver-misconfig/reset.sh"
lines="$(sed -n "/<<'REMOTE'/,/^REMOTE\$/p" "$reset" | sed '1d;$d' | wc -l)"
(( lines > 8 )) || fail "could not count the remote script lines ($lines)"
for ((n = 1; n < lines; n++)); do
  "$inject" controlplane >/dev/null 2>&1 || fail "cut after line $n: inject failed (records left by the previous round?)"
  echo "$n" >"$MOCK_SSH_CUT_FILE"
  "$reset" controlplane >/dev/null 2>&1 || true
  rc=0; out="$("$reset" controlplane 2>&1)" || rc=$?
  ((rc == 0)) || fail "cut after line $n: second reset exit $rc: $out"
  expect_eq "$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')" "$APISERVER_SHA" "cut after line $n: original manifest"
  expect_eq "$(lab4_records)" "" "cut after line $n: no records or leftovers"
done
ok "every one of $((lines - 1)) reset cut points recovers"
