#!/usr/bin/env bash
# Labs 5 to 10: a scenario was fixed by hand and its namespace not yet cleaned up.
# A new inject that is refused must not lose the record of that namespace, or
# reset could never delete it. fail: inject cannot check whether it exists and
# must change nothing. absent: the check misses it and the creation is refused.
# Regression: the new mark overwrote the recorded one before the creation
# (found by Codex's review of fae2415).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
seed_corefile
for check in fail absent; do
  for lab in cni-cross-node service-no-endpoints service-wrong-targetport coredns-broken readiness-probe-failing kube-proxy-broken; do
    rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$MOCK_STATE"/probe-path "$MOCK_STATE"/proxy-* "$HOME/.k8s-break-fix"
    rm -rf "$MOCK_STATE/iptables-rule" "${MOCK_STATE:?}/root"
    seed_corefile
    "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
    # the manual fix, and a verify that marks the state as recovered
    rm -f "$MOCK_STATE"/svc-* "$MOCK_STATE"/probe-path "$MOCK_STATE"/proxy-affinity "$MOCK_STATE/iptables-rule"
    seed_corefile
    "$R/scenarios/$lab/verify.sh" --once >/dev/null 2>&1 || fail "$lab: verify failed after the manual fix"
    rc=0; out="$(NS_CHECK=$check "$R/scenarios/$lab/inject.sh" 2>&1)" || rc=$?
    expect_ne "$rc" 0 "$check, $lab: the second inject is refused"
    [[ "$check" != fail ]] || expect_eq "$(state_status)" recovered "$check, $lab: it changed nothing"
    rc=0; out="$("$R/scenarios/$lab/reset.sh" 2>&1)" || rc=$?
    expect_eq "$rc" 0 "$check, $lab: reset still knows its namespace: $out"
    [[ ! -e "$MOCK_STATE/ns" ]] || fail "$check, $lab: namespace left"
  done
done
