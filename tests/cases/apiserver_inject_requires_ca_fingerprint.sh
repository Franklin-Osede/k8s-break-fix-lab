#!/usr/bin/env bash
# Lab 4 takes the API server down, and its reset can then only identify the
# cluster by the recorded CA fingerprint. So inject must refuse (and change
# nothing) when no verified fingerprint can be recorded, here because the
# kubeconfig has no certificate-authority-data. Regression: inject went ahead,
# and reset then refused to run while the API was down.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 INJECT_TIMEOUT=6
seed_apiserver_manifest
rc=0; out="$(MOCK_CA_DATA="" "$R/scenarios/kube-apiserver-misconfig/inject.sh" controlplane 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject refuses: $out"
grep -q "Refusing to inject" <<<"$out" || fail "unexpected output: $out"
expect_eq "$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')" "$APISERVER_SHA" "manifest untouched"
expect_ne "$(state_status)" active "no injection recorded"
