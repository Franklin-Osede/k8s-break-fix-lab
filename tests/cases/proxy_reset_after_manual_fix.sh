#!/usr/bin/env bash
# Lab 10: the fix of the video (kubectl edit) deletes only the affinity and
# leaves the ownership mark. reset must remove that mark, or a later identical
# affinity set by somebody else would look like this lab's.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
[[ -s "$MOCK_STATE/proxy-owner" ]] || fail "inject left no ownership mark"
rm -f "$MOCK_STATE/proxy-affinity"
"$R/scenarios/kube-proxy-broken/reset.sh" >/dev/null 2>&1 || fail "reset failed"
[[ ! -e "$MOCK_STATE/proxy-owner" ]] || fail "ownership mark left"
ok "ownership mark removed"
expect_eq "$(state_status)" recovered "state recovered"
