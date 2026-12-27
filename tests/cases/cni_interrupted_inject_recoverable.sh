#!/usr/bin/env bash
# Lab 5: the injection can stop after ANY line of its node-side script. reset
# must always leave no rule, no record and no namespace.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 MOCK_SSH_CUT_FILE="$MOCK_STATE/cut"
inject="$R/scenarios/cni-cross-node/inject.sh"
dir="$MOCK_STATE/root/var/lib/k8s-break-fix/cni-cross-node"
lines="$(sed -n "/<<'REMOTE'/,/^REMOTE\$/p" "$inject" | sed '1d;$d' | wc -l)"
((lines > 10)) || fail "could not count the remote script lines ($lines)"
for ((n = lines - 8; n < lines; n++)); do
  echo "$n" >"$MOCK_SSH_CUT_FILE"
  rc=0; "$inject" >/dev/null 2>&1 || rc=$?
  ((rc != 0)) || fail "cut after line $n: inject reported success"
  rc=0; out="$("$R/scenarios/cni-cross-node/reset.sh" 2>&1)" || rc=$?
  ((rc == 0)) || fail "cut after line $n: reset exit $rc: $out"
  [[ ! -e "$MOCK_STATE/iptables-rule" ]] || fail "cut after line $n: rule left"
  expect_eq "$(ls -A "$dir" 2>/dev/null)" "" "cut after line $n: no records"
  [[ ! -e "$MOCK_STATE/ns" ]] || fail "cut after line $n: namespace left"
done
"$inject" >/dev/null 2>&1 || fail "full inject failed after the cut runs"
ok "the next inject starts"
