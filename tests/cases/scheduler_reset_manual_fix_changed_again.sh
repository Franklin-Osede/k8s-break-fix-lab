#!/usr/bin/env bash
# Lab 11: the manifest was fixed by hand and works, but somebody breaks it during
# the last health check of reset. It was never proven to work: the records stay
# and nothing is recovered. Regression: they were deleted (Codex, 788bd6d).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=6
seed_scheduler_manifest
LAB="$R/scenarios/kube-scheduler-misconfig"
"$LAB/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
echo "# my note" >>"$SCHEDULER_MANIFEST"
fix() { sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"; }
fix
rc=0; out="$(MOCK_BREAK_MANIFEST="$SCHEDULER_MANIFEST" "$LAB/reset.sh" controlplane 2>&1)" || rc=$?
grep -q 'kube-scheduler\.conf' "$SCHEDULER_MANIFEST" || fail "test setup: the manifest was not changed"
expect_eq "$rc" 1 "not healthy: $out"
grep -q "changed again during the check" <<<"$out" || fail "stopped for another reason: $out"
expect_eq "$(lab11_records)" "injected.sha256 kube-scheduler.yaml.orig " "records kept"
expect_ne "$(state_status)" recovered "state not recovered"
[[ -e "$MOCK_STATE/ns" ]] || fail "namespace deleted"
fix
rc=0; out="$("$LAB/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "fixed again: reset finishes: $out"
expect_eq "$(lab11_records)" "" "records removed"
expect_eq "$(tail -n 1 "$SCHEDULER_MANIFEST")" "# my note" "the manual fix is kept"
