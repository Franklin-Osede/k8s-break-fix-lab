#!/usr/bin/env bash
# Blind mode: check says fixed or not, never what it looked at, and the next scenario
# waits for the reset. Regression: verify.sh's own output was shown, and a skipped
# reset left the old workload without a record of whose it was.
source "$(dirname "$0")/_lib.sh"
leaks='kubelet|containerd|coredns|proxy|targetport|endpoint|probe|scheduler|apiserver|cni|service-'
for lab in kubelet-down containerd-down coredns-broken service-wrong-targetport kube-proxy-broken; do
  seed_corefile
  seed_active "$lab"
  # Every reason to fail at once: each lab sees its own.
  rc=0; out="$(MOCK_NODE_READY=False MOCK_WEB_DOWN_ONLY=1 "$R/scripts/random.sh" check 2>&1)" || rc=$?
  expect_eq "$rc" 1 "$lab: not fixed"
  ! grep -v 'last-check.log\|cluster' <<<"$out" | grep -qiE "$leaks" || fail "$lab: check gives it away: $out"
  grep -q "NOT FIXED" "$HOME/.k8s-break-fix/last-check.log" || fail "$lab: no details kept"
done
seed_active kubelet-down
out="$("$R/scripts/random.sh" check 2>&1)" || fail "check failed: $out"
grep -q "random.sh reset" <<<"$out" || fail "no reminder to reset: $out"
before="$(cat "$STATE_FILE")"
rc=0; out="$("$R/scripts/random.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "no new scenario before the reset: $out"
grep -q "not cleaned up" <<<"$out" || fail "refused for another reason: $out"
expect_eq "$(cat "$STATE_FILE")" "$before" "nothing was injected"
"$R/scripts/random.sh" reset >/dev/null 2>&1 || fail "reset failed"
[[ ! -e "$HOME/.k8s-break-fix/cleanup-pending" ]] || fail "still pending after the reset"
ok "the reset clears it"
