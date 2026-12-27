#!/usr/bin/env bash
# Lab 7: the CoreDNS ConfigMap changes between the read and the patch. inject
# and reset must both be rejected and keep the other change. Regression: a
# merge patch wrote the whole Corefile over it.
source "$(dirname "$0")/_lib.sh"
seed_corefile
rc=0; MOCK_CM_CONCURRENT=1 "$R/scenarios/coredns-broken/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "inject fails"
grep -q "added by somebody else" "$MOCK_STATE/Corefile" || fail "inject overwrote the other change"
! grep -q "kubernets" "$MOCK_STATE/Corefile" || fail "inject broke the Corefile"
ok "inject kept the other change"
rc=0; out="$("$R/scenarios/coredns-broken/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 0 "reset cleans up a rejected inject: $out"
expect_eq "$(state_status)" recovered "state recovered"
"$R/scenarios/coredns-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rc=0; out="$(MOCK_CM_CONCURRENT=1 "$R/scenarios/coredns-broken/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "reset stops with an error: $out"
expect_eq "$(grep -c "added by somebody else" "$MOCK_STATE/Corefile")" 2 "reset kept the other change"
[[ -s "$HOME/.k8s-break-fix/coredns-broken/Corefile.orig" ]] || fail "the saved original was lost"
ok "the saved original is kept"
