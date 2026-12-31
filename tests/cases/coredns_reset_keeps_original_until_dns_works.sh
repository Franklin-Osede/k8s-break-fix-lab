#!/usr/bin/env bash
# Lab 7: a wrong edit that removes the typo and still loads (a misspelt zone, or
# no kubernetes block at all). Regression: reset took it for a repair and deleted
# the saved original BEFORE it checked the names, so the command of the scenario
# page had nothing to put back.
source "$(dirname "$0")/_lib.sh"
LAB="$R/scenarios/coredns-broken"
ORIG="$HOME/.k8s-break-fix/coredns-broken/Corefile.orig"

wrong_zone() { sed -i 's/kubernets cluster\.local/kubernetes cluster.loca/' "$MOCK_STATE/Corefile"; }
no_block() { sed -i '/kubernets /,/^    }/d' "$MOCK_STATE/Corefile"; }

for edit in wrong_zone no_block; do
  seed_corefile
  "$LAB/inject.sh" >/dev/null 2>&1 || fail "$edit: inject failed"
  "$edit"
  sha="$(corefile_sha)"
  for n in 1 2; do
    rc=0; out="$("$LAB/reset.sh" 2>&1)" || rc=$?
    expect_eq "$rc" 1 "$edit: reset $n says not fixed: $out"
    [[ -s "$ORIG" ]] || fail "$edit: reset $n deleted the saved original"
    ok "$edit: reset $n keeps the saved original"
    grep -qF "$ORIG" <<<"$out" || fail "$edit: reset $n does not say where the original is"
    expect_eq "$(corefile_sha)" "$sha" "$edit: reset $n leaves the edit"
    expect_eq "$(state_status)" active "$edit: reset $n: still active"
  done
  cp "$ORIG" "$MOCK_STATE/Corefile"        # the command of the scenario page
  "$LAB/reset.sh" >/dev/null 2>&1 || fail "$edit: reset failed with the original back"
  expect_eq "$(state_status)" recovered "$edit: recovered with the original back"
  [[ ! -e "$ORIG" ]] || fail "$edit: records left"
done
