#!/usr/bin/env bash
# Labs 5 to 10: between reset's checks and its deletion somebody replaces the
# namespace by one with the same name, labels and annotations. The deletion is by
# UID, so the API rejects it. The next reset must not take it for ours either:
# the recorded UID is another one. Regressions: reset deleted by name (Codex's
# review of e2cb3d9); the second reset only compared the mark and deleted the
# new namespace (Codex's review of fae2415).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
seed_corefile
for lab in cni-cross-node service-no-endpoints service-wrong-targetport coredns-broken readiness-probe-failing kube-proxy-broken; do
  rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$MOCK_STATE"/probe-path "$MOCK_STATE"/proxy-* "$HOME/.k8s-break-fix"
  "$R/scenarios/$lab/inject.sh" >/dev/null 2>&1 || fail "$lab: inject failed"
  rc=0; out="$(MOCK_NS_REPLACED=1 "$R/scenarios/$lab/reset.sh" 2>&1)" || rc=$?
  [[ -e "$MOCK_STATE/ns" ]] || fail "$lab: reset deleted somebody else's namespace"
  expect_ne "$rc" 0 "$lab: reset reports it: $out"
  expect_ne "$(state_status)" recovered "$lab: state not recovered"
  for n in 2 3; do
    rc=0; "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || rc=$?
    [[ -e "$MOCK_STATE/ns" ]] || fail "$lab: reset $n deleted a namespace with another UID"
    expect_eq "$rc" 2 "$lab: reset $n: same mark, another UID: an error"
    expect_ne "$(state_status)" recovered "$lab: reset $n: state not recovered"
  done
done
