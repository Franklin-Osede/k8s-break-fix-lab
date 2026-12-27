#!/usr/bin/env bash
# Lab 4: the injection can be interrupted after ANY line of its node-side
# script. For every cut point, reset.sh (run with the API possibly down) must
# leave the original manifest, no records and no leftovers, so the next inject
# works. Regression: inject used to edit the live manifest before saving
# injected.sha256; a cut in between left a broken control plane that reset
# called "nothing recorded".
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=6 MOCK_SSH_CUT_FILE="$MOCK_STATE/cut"
seed_apiserver_manifest
# Register the cluster (and its CA) while the API answers.
"$R/scenarios/kube-apiserver-misconfig/verify.sh" --once controlplane >/dev/null
inject="$R/scenarios/kube-apiserver-misconfig/inject.sh"
reset="$R/scenarios/kube-apiserver-misconfig/reset.sh"
lines="$(sed -n "/<<'REMOTE'/,/^REMOTE\$/p" "$inject" | sed '1d;$d' | wc -l)"
(( lines > 10 )) || fail "could not count the remote script lines ($lines)"
for ((n = 1; n < lines; n++)); do
  echo "$n" >"$MOCK_SSH_CUT_FILE"
  rc=0; "$inject" controlplane >/dev/null 2>&1 || rc=$?
  ((rc != 0)) || fail "cut after line $n: inject reported success"
  rc=0; out="$("$reset" controlplane 2>&1)" || rc=$?
  ((rc == 0)) || fail "cut after line $n: reset exit $rc: $out"
  expect_eq "$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')" "$APISERVER_SHA" "cut after line $n: original manifest"
  expect_eq "$(lab4_records)" "" "cut after line $n: no records or leftovers"
done
ok "every one of $((lines - 1)) cut points recovers"
"$inject" controlplane >/dev/null 2>&1 || fail "full inject failed after the cut runs"
"$reset" controlplane >/dev/null 2>&1 || fail "reset after full inject failed"
expect_eq "$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')" "$APISERVER_SHA" "full inject + reset restores the original"
