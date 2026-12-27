#!/usr/bin/env bash
# The namespace is created, but kubectl create reports an error (the answer was
# lost), or inject is killed before recording the UID. The pending mark proves
# that it is ours, so reset deletes it. A pending mark that is not on the
# namespace proves nothing.
source "$(dirname "$0")/_lib.sh"
lab="$R/scenarios/service-no-endpoints"; dir="$HOME/.k8s-break-fix"
rc=0; MOCK_NS_CREATE_LOST=1 MOCK_APPLY_FAIL=1 "$lab/inject.sh" >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "lost answer: inject fails"
[[ -e "$MOCK_STATE/ns" ]] || fail "test setup: the namespace should exist"
touch "$MOCK_STATE/no-workload"
"$lab/reset.sh" >/dev/null 2>&1 || fail "lost answer: reset failed"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "lost answer: namespace left"
ok "lost answer: reset deletes it"
MOCK_APPLY_FAIL=1 "$lab/inject.sh" >/dev/null 2>&1 && fail "test setup: inject should fail"
cat "$MOCK_STATE/ns-mark" >"$dir/namespace-pending"; rm -f "$dir/namespace-record"   # as if killed before recording
"$lab/reset.sh" >/dev/null 2>&1 || fail "killed: reset failed"
[[ ! -e "$MOCK_STATE/ns" ]] || fail "killed: namespace left"
ok "killed before recording: reset deletes it"
MOCK_APPLY_FAIL=1 "$lab/inject.sh" >/dev/null 2>&1 && fail "test setup: inject should fail"
echo "20260101T000000Z-1-1" >"$dir/namespace-pending"; rm -f "$dir/namespace-record"
rc=0; "$lab/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 2 "another pending mark: reset stops"
[[ -e "$MOCK_STATE/ns" ]] || fail "another pending mark: namespace deleted"
ok "another pending mark: namespace kept"
