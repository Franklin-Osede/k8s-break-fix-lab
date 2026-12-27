#!/usr/bin/env bash
# Lab 4: /readyz failing is not enough evidence; the API server can be down
# for another reason. inject marks the scenario active only when the newest
# kube-apiserver container failed on the bad flag ("unknown flag:
# --etcd-server", the wording seen on the real cluster). Otherwise it fails,
# and reset restores the manifest. Regression: any /readyz failure counted.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=3
seed_apiserver_manifest
rc=0; out="$(MOCK_APISERVER_LOG="Error: something else went wrong" INJECT_TIMEOUT=6 \
  "$R/scenarios/kube-apiserver-misconfig/inject.sh" controlplane 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject fails without the flag evidence: $out"
expect_ne "$(state_status)" active "state is not active"
"$R/scenarios/kube-apiserver-misconfig/reset.sh" controlplane >/dev/null 2>&1 || fail "reset failed"
expect_eq "$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')" "$APISERVER_SHA" "reset restored the manifest"
rc=0; INJECT_TIMEOUT=10 "$R/scenarios/kube-apiserver-misconfig/inject.sh" controlplane >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "with the flag evidence, inject completes"
expect_eq "$(state_status)" active "state active"
"$R/scenarios/kube-apiserver-misconfig/reset.sh" controlplane >/dev/null 2>&1 || fail "final reset failed"
