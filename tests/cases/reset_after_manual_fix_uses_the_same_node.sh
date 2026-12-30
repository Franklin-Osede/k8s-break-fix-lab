#!/usr/bin/env bash
# After a manual fix that verify.sh accepted, a reset without a node cleans up the node
# that was broken. Regression: it looked at node01, left the records on node02, and the
# next inject there refused to start.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=5 INJECT_TIMEOUT=5
seed_kubelet_config
LAB2="$R/scenarios/kubelet-misconfig"
"$LAB2/inject.sh" node02 >/dev/null 2>&1 || fail "inject failed"
sed -i 's|\(clientCAFile: .*\)x$|\1|' "$KUBELET_CONFIG"
"$LAB2/verify.sh" >/dev/null 2>&1 || fail "verify failed"
expect_eq "$(state_status)" recovered "fixed by hand"
out="$("$LAB2/reset.sh" 2>&1)" || fail "reset failed: $out"
grep -q "on node02 is already the original" <<<"$out" || fail "it looked at another node: $out"
expect_eq "$(lab2_records)" "" "no records left"
seed_active kubelet-misconfig node02
sed -i 's/active/recovered/' "$STATE_FILE"
out="$("$LAB2/reset.sh" node01 2>&1)" || fail "an explicit node is refused after the recovery: $out"
ok "another node can be named once it is recovered"
