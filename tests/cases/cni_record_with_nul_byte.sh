#!/usr/bin/env bash
# Lab 5: a NUL byte in the record on the node. Bash drops it, so the corrupt
# record looked valid. reset must stop and keep both the record and the rule.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
rec="$MOCK_STATE/root/var/lib/k8s-break-fix/cni-cross-node/record"
"$R/scenarios/cni-cross-node/inject.sh" >/dev/null 2>&1 || fail "inject failed"
good="$(cat "$rec")"
printf '%s\0%s\n' "${good:0:2}" "${good:2}" >"$rec"; before="$(sha256sum <"$rec")"
rc=0; "$R/scenarios/cni-cross-node/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 2 "reset stops"
[[ -e "$MOCK_STATE/iptables-rule" ]] || fail "reset acted on a corrupt record"
expect_eq "$(sha256sum <"$rec")" "$before" "the record is kept"
echo "$good" >"$rec"
"$R/scenarios/cni-cross-node/reset.sh" >/dev/null 2>&1 || fail "reset failed with the valid record"
[[ ! -e "$MOCK_STATE/iptables-rule" ]] || fail "rule left"
ok "with the valid record reset finishes"
