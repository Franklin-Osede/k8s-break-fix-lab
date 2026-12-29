#!/usr/bin/env bash
# Lab 2: a repair that works but is not byte-identical (here, an extra comment).
# reset must keep it, remove the records and allow a new injection. Regression:
# the records stayed for ever and inject refused (exit 5).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=1
seed_kubelet_config
LAB="$R/scenarios/kubelet-misconfig"
"$LAB/inject.sh" >/dev/null 2>&1 || fail "inject failed"
sed -i 's|ca\.crtx$|ca.crt|' "$KUBELET_CONFIG"
echo "# my note" >>"$KUBELET_CONFIG"
rc=0; out="$(MOCK_NODE_READY=False "$LAB/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 1 "an unhealthy node keeps failing: $out"
expect_ne "$(lab2_records)" "" "records kept while the node is not healthy"
rc=0; out="$("$LAB/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 0 "healthy: reset finishes: $out"
expect_eq "$(lab2_records)" "" "records removed"
expect_eq "$(tail -n 1 "$KUBELET_CONFIG")" "# my note" "the manual fix is kept"
expect_eq "$(state_status)" recovered "state recovered"
"$LAB/inject.sh" >/dev/null 2>&1 || fail "the lab cannot be injected again"
ok "the lab can be injected again"
