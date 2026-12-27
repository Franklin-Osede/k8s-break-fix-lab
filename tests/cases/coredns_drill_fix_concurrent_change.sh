#!/usr/bin/env bash
# Lab 7: the Corefile changes between F01's read and its patch. The patch is
# rejected, the change stays and CoreDNS is not restarted. Regression: F01
# overwrote it, restarted CoreDNS and passed (found by Codex's review of e2cb3d9).
source "$(dirname "$0")/_lib.sh"
seed_corefile
"$R/scenarios/coredns-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
export RUN_DIR="$MOCK_STATE/run"; mkdir -p "$RUN_DIR"
rc=0; MOCK_CM_CONCURRENT=1 "$R/scenarios/coredns-broken/drill.sh" fix node01 >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "the drill's fix fails"
grep -q "added by somebody else" "$MOCK_STATE/Corefile" || fail "F01 overwrote the other change"
ok "the other change is kept"
! grep -q '### F02' "$RUN_DIR/transcript.md" || fail "the drill restarted CoreDNS after a rejected patch"
ok "CoreDNS is not restarted"
rm -f "${RUN_DIR:?}"/*
"$R/scenarios/coredns-broken/drill.sh" fix node01 >/dev/null 2>&1 || true
! grep -q "kubernets" "$MOCK_STATE/Corefile" || fail "F01 did not fix the typo"
grep -q "added by somebody else" "$MOCK_STATE/Corefile" || fail "F01 lost the other change"
ok "without a concurrent change F01 fixes only the typo"
