#!/usr/bin/env bash
# Lab 7: the Corefile was edited and the namespace of the lab is gone, or lost its
# client. Nothing can prove that names resolve, so the saved original must stay.
# Regression: reset deleted it and marked the state recovered.
source "$(dirname "$0")/_lib.sh"
LAB="$R/scenarios/coredns-broken"
ORIG="$HOME/.k8s-break-fix/coredns-broken/Corefile.orig"
seed_corefile
"$LAB/inject.sh" >/dev/null 2>&1 || fail "inject failed"
sed -i 's/kubernets cluster\.local/kubernetes cluster.loca/' "$MOCK_STATE/Corefile"
touch "$MOCK_STATE/no-workload"            # reset deletes such a namespace
for n in "incomplete workload" "no namespace"; do
  rc=0; out="$("$LAB/reset.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 1 "$n: reset does not call it recovered: $out"
  [[ -s "$ORIG" ]] || fail "$n: the saved original is gone"
  grep -qF "$ORIG" <<<"$out" || fail "$n: it does not say where the original is"
  expect_eq "$(state_status)" active "$n: still active"
done
[[ ! -e "$MOCK_STATE/ns" ]] || fail "the second reset still had a namespace"
cp "$ORIG" "$MOCK_STATE/Corefile"
"$LAB/reset.sh" >/dev/null 2>&1 || fail "reset failed with the original back"
expect_eq "$(state_status)" recovered "recovered with the original back"
