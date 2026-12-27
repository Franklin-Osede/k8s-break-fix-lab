#!/usr/bin/env bash
# Lab 5: somebody adds a firewall rule for the same port with the comment
# node-hardening. Ours has a comment unique to the injection, so reset and the
# drill's F01 remove only that one. Regression: reset removed every rule with
# the fixed comment (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
theirs="-p udp --dport 8472 -m comment --comment node-hardening -j DROP"
inject() { "$R/scenarios/cni-cross-node/inject.sh" >/dev/null 2>&1 || fail "inject failed"; }
inject
echo "$theirs" >>"$MOCK_STATE/iptables-rule"
"$R/scenarios/cni-cross-node/reset.sh" >/dev/null 2>&1 || true
expect_eq "$(cat "$MOCK_STATE/iptables-rule" 2>/dev/null)" "$theirs" "reset removes only its own rule"
rm -f "$MOCK_STATE/iptables-rule"
"$R/scenarios/cni-cross-node/reset.sh" >/dev/null 2>&1 || fail "cleanup failed"
inject
echo "$theirs" >>"$MOCK_STATE/iptables-rule"
export RUN_DIR="$MOCK_STATE/run"; mkdir -p "$RUN_DIR"
printf 'VXLAN_PORT=8472\nWEB_IP=10.244.2.94\n' >"$RUN_DIR/drill.vars"
"$R/scenarios/cni-cross-node/drill.sh" fix node01 >/dev/null 2>&1 || true
expect_eq "$(cat "$MOCK_STATE/iptables-rule" 2>/dev/null)" "$theirs" "F01 removes only the injected rule"
