#!/usr/bin/env bash
# Lab 7: a reset interrupted between restoring the Corefile and restarting
# CoreDNS leaves the original Corefile and crashing pods. The next reset must
# restart CoreDNS. Regression: it only removed the records.
source "$(dirname "$0")/_lib.sh"
seed_corefile
"$R/scenarios/coredns-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
cp "$HOME/.k8s-break-fix/coredns-broken/Corefile.orig" "$MOCK_STATE/Corefile"
touch "$MOCK_STATE/coredns-stuck"
"$R/scenarios/coredns-broken/reset.sh" >/dev/null 2>&1 || fail "reset failed"
[[ ! -e "$MOCK_STATE/coredns-stuck" ]] || fail "CoreDNS was not restarted"
ok "CoreDNS restarted"
expect_eq "$(corefile_sha)" "$ORIG_SHA" "original Corefile"
