#!/usr/bin/env bash
# Lab 5: iptables -C exits 1 when there is no such rule; exit 4 (permission,
# locked table) means it could not look. reset must stop with an error and keep
# the port record. Regression: any error counted as "rule already gone", the
# record was deleted and the rule stayed for ever.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
rec="$MOCK_STATE/root/var/lib/k8s-break-fix/cni-cross-node/port"
"$R/scenarios/cni-cross-node/inject.sh" >/dev/null 2>&1 || fail "inject failed"
[[ -e "$MOCK_STATE/iptables-rule" && "$(cat "$rec")" == 8472 ]] || fail "test setup: rule and record expected"
rc=0; out="$(MOCK_IPTABLES_FAIL=1 "$R/scenarios/cni-cross-node/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset exits 2: $out"
[[ -f "$rec" ]] || fail "the port record was lost"
ok "record kept"
expect_ne "$(state_status)" recovered "state not recovered"
"$R/scenarios/cni-cross-node/reset.sh" >/dev/null 2>&1 || fail "reset failed once iptables works"
[[ ! -e "$MOCK_STATE/iptables-rule" && ! -e "$rec" ]] || fail "rule or record left"
ok "rule and record removed"
expect_eq "$(state_status)" recovered "state recovered"
