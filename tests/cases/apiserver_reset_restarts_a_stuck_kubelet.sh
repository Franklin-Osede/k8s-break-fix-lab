#!/usr/bin/env bash
# Lab 4: a kubelet restarted while the API server was down ignores the repaired
# manifest until its next restart. reset.sh then restarts it once, but never while the
# manifest is still wrong. Regression: reset failed although the manifest was right,
# and had already removed the records.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=1 INJECT_TIMEOUT=10
seed_apiserver_manifest
LAB4="$R/scenarios/kube-apiserver-misconfig"
restarted() { [[ -e "$MOCK_STATE/kubelet-restarted" ]]; }
"$LAB4/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
sed -i 's|- --etcd-server=.*|- --etcd-servers=https://127.0.0.1:9999|' "$APISERVER_MANIFEST"
rc=0; MOCK_KUBELET_STUCK=1 "$LAB4/reset.sh" controlplane >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 1 "another wrong manifest: not healthy"
! restarted || fail "the kubelet was restarted with a wrong manifest"
sed -i 's|- --etcd-servers=.*|- --etcd-servers=https://127.0.0.1:2379|' "$APISERVER_MANIFEST"
expect_eq "$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')" "$APISERVER_SHA" "repaired by hand"
rc=0; out="$(MOCK_KUBELET_STUCK=1 "$LAB4/verify.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "verify: the API server is still down"
grep -q "restart the kubelet once more" <<<"$out" || fail "verify gives no way out: $out"
rc=0; out="$(MOCK_KUBELET_STUCK=1 "$LAB4/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "reset recovers it: $out"
restarted || fail "the kubelet was not restarted"
expect_eq "$(state_status)" recovered "state recovered"
rm "$MOCK_STATE/kubelet-restarted"
"$LAB4/inject.sh" controlplane >/dev/null 2>&1 || fail "the next inject did not start"
"$LAB4/reset.sh" controlplane >/dev/null 2>&1 || fail "plain reset failed"
! restarted || fail "the kubelet was restarted without need"
ok "no restart when the API server comes back by itself"
