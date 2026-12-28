#!/usr/bin/env bash
# Lab 4: a manifest fixed by hand that is not byte for byte the original is kept,
# and its records go once the API server works. Regression: they stayed, reset
# could not remove them, and every later inject refused to start.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=6
seed_apiserver_manifest
LAB4="$R/scenarios/kube-apiserver-misconfig"
sha() { sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}'; }
"$LAB4/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
echo "# my note" >>"$APISERVER_MANIFEST"
rc=0; "$LAB4/reset.sh" controlplane >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 1 "changed but still broken: not healthy"
expect_ne "$(lab4_records)" "" "records kept while it does not work"
sed -i 's|- --etcd-server=|- --etcd-servers=|' "$APISERVER_MANIFEST"
fixed="$(sha)"
rc=0; out="$("$LAB4/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "fixed by hand: reset succeeds: $out"
expect_eq "$(sha)" "$fixed" "the manual fix is kept"
expect_eq "$(lab4_records)" "" "records removed"
expect_eq "$(state_status)" recovered "state recovered"
"$LAB4/inject.sh" controlplane >/dev/null 2>&1 || fail "the next inject did not start"
