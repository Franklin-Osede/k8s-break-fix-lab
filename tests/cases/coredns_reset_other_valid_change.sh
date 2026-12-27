#!/usr/bin/env bash
# Lab 7: the typo is fixed by hand and a comment is added. Every reset must give
# the same answer and keep the change. Regression: the first reset said
# recovered, the second exited 1 (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
seed_corefile
"$R/scenarios/coredns-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
sed -i 's/kubernets cluster/kubernetes cluster/; 1i # a comment of ours' "$MOCK_STATE/Corefile"
sha="$(corefile_sha)"
for n in 1 2; do
  rc=0; out="$("$R/scenarios/coredns-broken/reset.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 0 "reset $n exits 0: $out"
  expect_eq "$(state_status)" recovered "reset $n: state recovered"
  expect_eq "$(corefile_sha)" "$sha" "reset $n: the change is kept"
done
