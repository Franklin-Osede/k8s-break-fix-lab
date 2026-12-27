#!/usr/bin/env bash
# Lab 2: a reset interrupted between putting config.yaml back and restarting the
# kubelet. The next reset must restart a kubelet that is not running.
# Regression: it saw the original file and only removed the records.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=1 VERIFY_INTERVAL=1
seed_kubelet_config
"$R/scenarios/kubelet-misconfig/inject.sh" >/dev/null 2>&1 || fail "inject failed"
cp "$MOCK_STATE/root/var/lib/k8s-break-fix/kubelet-misconfig/config.yaml.orig" "$KUBELET_CONFIG"
rm -f "$MOCK_STATE/kubelet-restarted"
MOCK_KUBELET=activating "$R/scenarios/kubelet-misconfig/reset.sh" >/dev/null 2>&1 || true
[[ -e "$MOCK_STATE/kubelet-restarted" ]] || fail "the kubelet was not restarted"
ok "the kubelet was restarted"
expect_eq "$(lab2_records)" "" "records removed"
