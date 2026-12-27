#!/usr/bin/env bash
# Lab 10: the ownership mark can outlive the injected affinity. After a manual
# fix that removes only the affinity, somebody else sets an identical one:
# reset must not remove it. The spec changed twice, so
# the DaemonSet's generation no longer matches the mark. Regression: the mark
# alone counted as proof of ownership (found by Codex's review of 8a7cb5f).
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
same="$(cat "$MOCK_STATE/proxy-affinity")"
gen="$(cat "$MOCK_STATE/proxy-gen")"
# manual fix (+1), then the same affinity again (+1); the mark stays
printf '%s' "$((gen + 2))" >"$MOCK_STATE/proxy-gen"
out="$(VERIFY_TIMEOUT=1 "$R/scenarios/kube-proxy-broken/reset.sh" 2>&1)" && fail "reset reported success: $out"
expect_eq "$(cat "$MOCK_STATE/proxy-affinity" 2>/dev/null)" "$same" "reset keeps the affinity"
grep -q "spec changed after the injection" <<<"$out" || fail "no warning: $out"
expect_ne "$(state_status)" recovered "state not recovered"
