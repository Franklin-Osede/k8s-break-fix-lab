#!/usr/bin/env bash
# Lab 5: when the firewall cannot be read (whatever the exit code), reset must
# stop with an error and keep its record. Regression: any error, and later only
# exit 1, counted as "rule already gone": the record was deleted and the rule
# stayed for ever.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
rec="$MOCK_STATE/root/var/lib/k8s-break-fix/cni-cross-node/record"
"$R/scenarios/cni-cross-node/inject.sh" >/dev/null 2>&1 || fail "inject failed"
[[ -e "$MOCK_STATE/iptables-rule" && "$(cat "$rec")" == "8472 node-hardening-"* ]] || fail "test setup: rule and record expected"
for code in 4 1; do
  rc=0; out="$(MOCK_IPTABLES_FAIL=1 MOCK_IPTABLES_RC=$code "$R/scenarios/cni-cross-node/reset.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 2 "iptables exit $code: reset exits 2: $out"
  [[ -f "$rec" ]] || fail "iptables exit $code: the record was lost"
  ok "iptables exit $code: record kept"
  expect_ne "$(state_status)" recovered "iptables exit $code: state not recovered"
done
"$R/scenarios/cni-cross-node/reset.sh" >/dev/null 2>&1 || fail "reset failed once iptables works"
[[ ! -e "$MOCK_STATE/iptables-rule" && ! -e "$rec" ]] || fail "rule or record left"
ok "rule and record removed"
expect_eq "$(state_status)" recovered "state recovered"
