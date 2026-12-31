#!/usr/bin/env bash
# Lab 7: the typo is replaced by something CoreDNS cannot load. Regression: reset
# said "did not become ready after the restore", although it had restored
# nothing, and did not say where the original is.
source "$(dirname "$0")/_lib.sh"
LAB="$R/scenarios/coredns-broken"
ORIG="$HOME/.k8s-break-fix/coredns-broken/Corefile.orig"
seed_corefile
"$LAB/inject.sh" >/dev/null 2>&1 || fail "inject failed"
sed -i 's/kubernets /kubernetess /' "$MOCK_STATE/Corefile"
sha="$(corefile_sha)"
rc=0; out="$(COREDNS_NEVER_READY=1 "$LAB/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 1 "reset says not fixed: $out"
if grep -q "after the restore" <<<"$out"; then fail "it claims a restore"; fi
grep -qF "$ORIG" <<<"$out" || fail "it does not say where the original is"
[[ -s "$ORIG" ]] || fail "the saved original is gone"
expect_eq "$(corefile_sha)" "$sha" "the edit is left"
expect_eq "$(state_status)" active "still active"
