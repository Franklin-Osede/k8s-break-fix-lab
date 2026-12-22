#!/usr/bin/env bash
# Lab 3 verify.sh --once (used by selftest.sh) answers from one observation:
# exit 1 at once while containerd is down, without waiting VERIFY_TIMEOUT,
# and never creates a test pod on a broken node.
source "$(dirname "$0")/_lib.sh"
mkdir -p "$MOCK_STATE/pods"
start=$SECONDS
rc=0; out="$(MOCK_NODE_READY=False MOCK_CONTAINERD=inactive MOCK_CRI=cri-down VERIFY_TIMEOUT=30 \
  "$R/scenarios/containerd-down/verify.sh" --once node01)" || rc=$?
expect_eq "$rc" 1 "--once reports not fixed"
((SECONDS - start < 10)) || fail "--once waited $((SECONDS - start))s"
ok "--once answered without waiting"
grep -q "containerd=inactive" <<<"$out" || fail "unexpected output: $out"
ok "it names the stopped runtime"
expect_eq "$(find "$MOCK_STATE/pods" -type f | wc -l | tr -d ' ')" 0 "no test pod on a broken node"
rc=0; "$R/scenarios/containerd-down/verify.sh" --once node01 >/dev/null || rc=$?
expect_eq "$rc" 0 "--once on a healthy node passes"
