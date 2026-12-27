#!/usr/bin/env bash
# Lab 5: inject finds a record of an earlier run and cannot read the firewall.
# It must stop and keep the record. Regression: any iptables error counted as
# "rule gone", so the record was replaced and a second rule added.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
dir="$MOCK_STATE/root/var/lib/k8s-break-fix/cni-cross-node"
mkdir -p "$dir"; echo "4789 node-hardening-20260101T000000Z-1-1" >"$dir/record"
rc=0; MOCK_IPTABLES_FAIL=1 "$R/scenarios/cni-cross-node/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "inject fails"
expect_eq "$(cat "$dir/record" 2>/dev/null)" "4789 node-hardening-20260101T000000Z-1-1" "the earlier record is kept"
expect_ne "$(state_status)" active "state is not active"
