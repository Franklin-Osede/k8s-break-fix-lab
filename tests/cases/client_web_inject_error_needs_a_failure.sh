#!/usr/bin/env bash
# Labs 6 to 10: the error wget prints counts only if wget also failed.
# Regression: Labs 9 and 10 only looked at the text.
source "$(dirname "$0")/_lib.sh"
seed_corefile
# Lab 9 also expects a 404 from the probe path: checked on its own.
for lab in service-no-endpoints:http service-wrong-targetport:http coredns-broken:http \
  readiness-probe-failing:http readiness-probe-failing:healthz kube-proxy-broken:http; do
  url="${lab#*:}"; lab="${lab%:*}"
  rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$MOCK_STATE"/probe-path "$MOCK_STATE"/proxy-* "$HOME/.k8s-break-fix"
  seed_corefile
  rc=0; out="$(MOCK_WGET_ERROR_OK="$url" "$R/scenarios/$lab/inject.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: inject fails: $out"
  grep -q "could not be confirmed\|Could not confirm" <<<"$out" || fail "$lab: stopped for another reason: $out"
  expect_eq "$(state_status)" failed "$lab: state is failed, not active"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
done
