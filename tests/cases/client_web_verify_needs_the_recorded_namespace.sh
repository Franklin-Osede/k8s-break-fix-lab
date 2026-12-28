#!/usr/bin/env bash
# Labs 6 to 10: a namespace with the right name and label, but without the
# recorded UID, proves nothing, also if it is replaced while verify looks.
# Regression: only the label was checked, once (same as Lab 11).
source "$(dirname "$0")/_lib.sh"
seed_corefile
rec="$HOME/.k8s-break-fix/namespace-uid"
for lab in service-no-endpoints service-wrong-targetport coredns-broken readiness-probe-failing kube-proxy-broken; do
  rm -rf "$MOCK_STATE"/ns* "$HOME/.k8s-break-fix"
  "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
  # Fixed, so that only the namespace can be wrong.
  rm -f "$MOCK_STATE"/svc-selector "$MOCK_STATE"/svc-target "$MOCK_STATE"/probe-path "$MOCK_STATE"/proxy-*
  seed_corefile
  uid="$(cat "$rec")"
  refuses() { # <label> <text>
    rc=0; out="$("$R/scenarios/$lab/verify.sh" --once 2>&1)" || rc=$?
    expect_eq "$rc" 2 "$lab, $1: verify stops: $out"
    grep -qF "$2" <<<"$out" || fail "$lab, $1: stopped for another reason: $out"
    expect_eq "$(state_status)" active "$lab, $1: state untouched"
  }
  printf 'uid-of-somebody-else' >"$MOCK_STATE/ns-uid"; refuses "another UID" "created the one with UID ${uid}"
  printf '%s' "$uid" >"$MOCK_STATE/ns-uid"
  rm -f "$rec"; refuses "no record" "no valid record"
  echo "x|y; z" >"$rec"; refuses "malformed record" "malformed"
  echo "$uid" >"$rec"
  export MOCK_NS_SWAPPED=1; refuses "replaced meanwhile" "created the one with UID ${uid}"; unset MOCK_NS_SWAPPED
  printf '%s' "$uid" >"$MOCK_STATE/ns-uid"
  rc=0; out="$("$R/scenarios/$lab/verify.sh" --once 2>&1)" || rc=$?
  expect_eq "$rc" 0 "$lab: with the right record it is fixed: $out"
done
