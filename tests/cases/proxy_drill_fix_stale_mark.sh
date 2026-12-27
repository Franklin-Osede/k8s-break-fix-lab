#!/usr/bin/env bash
# Lab 10: same as proxy_stale_mark_keeps_foreign_affinity, for the drill's F01:
# with a stale ownership mark its patch must be rejected. Regression: the patch
# tested only the mark and the affinity (found by Codex's review of 8a7cb5f).
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
same="$(cat "$MOCK_STATE/proxy-affinity")"
printf '%s' "$(($(cat "$MOCK_STATE/proxy-gen") + 2))" >"$MOCK_STATE/proxy-gen"
export RUN_DIR="$MOCK_STATE/run"; mkdir -p "$RUN_DIR"
rc=0; "$R/scenarios/kube-proxy-broken/drill.sh" fix node01 >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "the drill's fix fails"
expect_eq "$(cat "$MOCK_STATE/proxy-affinity" 2>/dev/null)" "$same" "F01 keeps the affinity"
! grep -q '### F02' "$RUN_DIR/transcript.md" || fail "the drill went on after a rejected patch"
ok "the drill stops at F01"
