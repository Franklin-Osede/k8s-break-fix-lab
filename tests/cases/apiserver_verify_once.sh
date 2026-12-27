#!/usr/bin/env bash
# Lab 4: verify.sh --once (used by selftest.sh) answers from one observation:
# exit 1 at once while the API server is down, without waiting VERIFY_TIMEOUT
# or dying on the cluster identity, and exit 0 once it answers again.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 INJECT_TIMEOUT=10
seed_apiserver_manifest
"$R/scenarios/kube-apiserver-misconfig/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
start=$SECONDS
rc=0; out="$(VERIFY_TIMEOUT=60 "$R/scenarios/kube-apiserver-misconfig/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "--once reports not fixed: $out"
((SECONDS - start < 10)) || fail "--once waited $((SECONDS - start))s"
ok "--once answered without waiting"
sed -i 's|- --etcd-server=|- --etcd-servers=|' "$APISERVER_MANIFEST"
rc=0; "$R/scenarios/kube-apiserver-misconfig/verify.sh" --once controlplane >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "--once passes once the API answers"
