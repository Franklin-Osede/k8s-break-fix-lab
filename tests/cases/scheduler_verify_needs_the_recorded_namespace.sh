#!/usr/bin/env bash
# Lab 11: a namespace with the right name and label, but without the recorded
# UID, proves nothing. Regression: only the label was checked (Codex, 3f3d27c).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"
rec="$HOME/.k8s-break-fix/namespace-uid"; uid="$(cat "$rec")"
refuses() {
  rc=0; out="$("$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$1: verify stops: $out"
  expect_eq "$(state_status)" active "$1: state untouched"
}
printf 'uid-of-somebody-else' >"$MOCK_STATE/ns-uid"; refuses "another UID"
grep -q "this lab created the one with UID ${uid}" <<<"$out" || fail "stopped for another reason: $out"
printf '%s' "$uid" >"$MOCK_STATE/ns-uid"
rm -f "$rec"; refuses "no record"
echo "x|y; z" >"$rec"; refuses "malformed record"
echo "$uid" >"$rec"
rc=0; out="$("$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "with the right record it is fixed: $out"
