#!/usr/bin/env bash
# Lab 11: a manifest fixed by hand that is not byte for byte the original is
# kept, and its records go once it is proven to work (they would block every
# later inject). While it does not work, everything is kept.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
echo "# my note" >>"$SCHEDULER_MANIFEST"
sha="$(scheduler_sha)"
rc=0; "$LAB11/reset.sh" controlplane >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 1 "changed but still broken: not healthy"
expect_eq "$(scheduler_sha)" "$sha" "the changed file is left alone"
expect_ne "$(lab11_records)" "" "records kept"
[[ -e "$MOCK_STATE/ns" ]] || fail "namespace deleted although the check failed"
expect_ne "$(state_status)" recovered "state not recovered"
sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"
sha="$(scheduler_sha)"
rc=0; out="$("$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "fixed by hand: reset succeeds: $out"
expect_eq "$(scheduler_sha)" "$sha" "the manual fix is kept"
expect_eq "$(lab11_records)" "" "records removed"
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "the next inject did not start"
