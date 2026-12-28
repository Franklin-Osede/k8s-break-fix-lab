#!/usr/bin/env bash
# Lab 11: inject breaks only the --kubeconfig line and leaves one web pod
# Pending; reset restores the exact original file and is a no-op afterwards.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
expect_eq "$(state_status)" active "state active"
expect_eq "$(grep -c 'kube-scheduler\.conf' "$SCHEDULER_MANIFEST")" 1 "only one line changed"
grep -q -- '- --kubeconfig=.*/kube-scheduler\.conf$' "$SCHEDULER_MANIFEST" || fail "the wrong line changed"
expect_eq "$(cat "$MOCK_STATE/web-replicas")" 2 "web scaled to two"
rc=0; out="$("$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "verify --once says not fixed: $out"
for n in 1 2; do
  rc=0; out="$("$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
  expect_eq "$rc" 0 "reset $n succeeds: $out"
  expect_eq "$(scheduler_sha)" "$SCHEDULER_SHA" "reset $n: original manifest"
  expect_eq "$(stat -c %a "$SCHEDULER_MANIFEST")" 600 "reset $n: permissions kept"
  expect_eq "$(lab11_records)" "" "reset $n: no records left"
  [[ ! -e "$MOCK_STATE/ns" ]] || fail "reset $n: namespace left"
  expect_eq "$(ls "$MOCK_STATE/pods")" "" "reset $n: no test pods left"
  expect_eq "$(state_status)" recovered "reset $n: state recovered"
done
