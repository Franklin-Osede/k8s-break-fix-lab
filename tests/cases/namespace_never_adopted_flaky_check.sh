#!/usr/bin/env bash
# The existence check says "not there", but somebody creates the namespace right
# after it, so inject goes on: the exclusive create must still refuse it, and
# reset must not delete it.
source "$(dirname "$0")/_lib.sh"
seed_corefile
printf '' >"$MOCK_STATE/ns"   # exists, no scenario label
rc=0; NS_CHECK=absent "$R/scenarios/coredns-broken/inject.sh" || rc=$?
expect_ne "$rc" 0 "inject refused"
expect_eq "$(cat "$MOCK_STATE/ns")" "" "foreign namespace not labelled"
expect_eq "$(corefile_sha)" "$ORIG_SHA" "CoreDNS untouched"
"$R/scenarios/coredns-broken/reset.sh" || true
[[ -e "$MOCK_STATE/ns" ]] || fail "reset deleted a namespace the lab did not create"
ok "reset left the foreign namespace alone"
