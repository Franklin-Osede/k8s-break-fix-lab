#!/usr/bin/env bash
# Labs 6 to 10: verify passes during reset, but deleting the namespace fails. The
# state must not say recovered until the cleanup has finished too. Regression:
# verify.sh marked it before the cleanup (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
seed_corefile
for lab in service-no-endpoints service-wrong-targetport coredns-broken readiness-probe-failing kube-proxy-broken; do
  rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$MOCK_STATE"/probe-path "$MOCK_STATE"/proxy-* "$HOME/.k8s-break-fix"
  "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
  rc=0; out="$(MOCK_NS_DELETE_FAIL=1 "$R/scenarios/$lab/reset.sh" 2>&1)" || rc=$?
  grep -q RECOVERED <<<"$out" || fail "$lab: test setup: verify should pass: $out"
  expect_eq "$rc" 2 "$lab: reset exits 2"
  expect_ne "$(state_status)" recovered "$lab: state not recovered"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: the next reset failed"
  expect_eq "$(state_status)" recovered "$lab: the next reset finishes the job"
  [[ ! -e "$MOCK_STATE/ns" ]] || fail "$lab: namespace left"
done
