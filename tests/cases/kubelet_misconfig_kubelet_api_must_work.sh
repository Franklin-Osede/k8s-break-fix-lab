#!/usr/bin/env bash
# Lab 2: the line with the CA file is deleted instead of corrected. The node gets
# Ready, but the kubelet refuses the API server, so kubectl logs and exec fail.
# Regression: verify said RECOVERED and reset deleted the saved original.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=1 VERIFY_INTERVAL=1 VERIFY_TIMEOUT=2
seed_kubelet_config
LAB="$R/scenarios/kubelet-misconfig"
"$LAB/inject.sh" >/dev/null 2>&1 || fail "inject failed"
sed -i '/clientCAFile:/d' "$KUBELET_CONFIG"
for args in "" "--once"; do
  rc=0; out="$("$LAB/verify.sh" $args 2>&1)" || rc=$?
  expect_eq "$rc" 1 "verify $args rejects it: $out"
  grep -q "^NOT FIXED: .*kubectl logs" <<<"$out" || fail "verify $args does not say why"
done
rc=0; out="$("$LAB/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 1 "reset says not fixed: $out"
grep -q config.yaml.orig <<<"$(lab2_records)" || fail "the saved original is gone"
ok "the saved original is kept"
expect_eq "$(state_status)" active "still active"
cp "$MOCK_STATE/root/var/lib/k8s-break-fix/kubelet-misconfig/config.yaml.orig" "$KUBELET_CONFIG"
"$LAB/reset.sh" >/dev/null 2>&1 || fail "reset failed with the original back"
expect_eq "$(state_status)" recovered "recovered with the original back"
