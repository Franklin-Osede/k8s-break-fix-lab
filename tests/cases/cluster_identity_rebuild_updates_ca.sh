#!/usr/bin/env bash
# After the lab cluster is rebuilt and registered anew (cluster-uid deleted, as
# the error message says), the recorded CA fingerprint must follow the new
# cluster: offline checks then accept the new CA and refuse the old one.
# Regression: the fingerprint was recorded once and never updated.
source "$(dirname "$0")/_lib.sh"
ctx() { bash -c "source '$R/scripts/lib.sh'; require_lab_context && echo ok" 2>&1; }
old=b2xkLWNh new=bmV3LWNh
out="$(MOCK_CA_DATA=$old ctx)"; grep -q '^ok$' <<<"$out" || fail "old cluster: $out"
rm -f "$HOME/.k8s-break-fix/cluster-uid"
out="$(MOCK_CLUSTER_UID=uid-rebuilt MOCK_CA_DATA=$new ctx)"; grep -q '^ok$' <<<"$out" || fail "rebuilt cluster: $out"
out="$(API=down MOCK_CA_DATA=$new ctx)"; grep -q '^ok$' <<<"$out" || fail "API down, new CA refused: $out"
ok "offline check accepts the rebuilt cluster's CA"
out="$(API=down MOCK_CA_DATA=$old ctx)" && fail "API down, old CA accepted: $out"
ok "offline check refuses the old cluster's CA"
