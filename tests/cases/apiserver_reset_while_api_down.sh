#!/usr/bin/env bash
# Lab 4 breaks the API server, so its reset and verify must work while the API
# does not answer: the cluster identity is checked offline (CA fingerprint
# recorded while the API answered), the manifest is restored over ssh, and
# verify then sees the API back. Regression: reset used to die at
# "Could not read the cluster identity" and could never restore.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=5 INJECT_TIMEOUT=10
seed_apiserver_manifest
"$R/scenarios/kube-apiserver-misconfig/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
grep -q -- '- --etcd-server=' "$APISERVER_MANIFEST" || fail "inject did not break the manifest"
expect_eq "$(state_status)" active "state active, API down"
rc=0; out="$("$R/scenarios/kube-apiserver-misconfig/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "reset with the API down succeeds: $out"
expect_eq "$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')" "$APISERVER_SHA" "original manifest restored"
expect_eq "$(stat -c %a "$APISERVER_MANIFEST")" 600 "manifest permissions kept"
expect_eq "$(lab4_records)" "" "no records left"
expect_eq "$(state_status)" recovered "state recovered"
rc=0; "$R/scenarios/kube-apiserver-misconfig/reset.sh" controlplane >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "second reset is a no-op"
