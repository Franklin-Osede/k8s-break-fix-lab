#!/usr/bin/env bash
# Lab 11: the scheduler works but web is not ready for a reason of its own.
# verify says not fixed, and reset can still clean up. Regression: reset asked for
# verify.sh and could never finish (Codex, 3f3d27c).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
export MOCK_WEB_UNREADY=1
rc=0; out="$("$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "reset finishes: $out"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "namespace left"
expect_eq "$(state_status)" recovered "state recovered"
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "the next inject did not start"
sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"
rc=0; out="$("$LAB11/verify.sh" --once controlplane 2>&1)" || rc=$?
expect_eq "$rc" 1 "verify still asks for web: $out"
printf 'uid-of-somebody-else' >"$MOCK_STATE/ns-uid"
rc=0; out="$("$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "a replaced namespace stops reset: $out"
grep -q "this lab created the one with UID" <<<"$out" || fail "stopped for another reason: $out"
[[ -e "$MOCK_STATE/ns" ]] || fail "somebody else's namespace deleted"
