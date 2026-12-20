#!/usr/bin/env bash
# A namespace break-fix-app that the lab did not create: inject must refuse,
# never label it, and reset must leave it alone.
source "$(dirname "$0")/_lib.sh"
seed_corefile
printf '' >"$MOCK_STATE/ns"   # exists, no scenario label
rc=0; "$R/scenarios/coredns-broken/inject.sh" || rc=$?
expect_ne "$rc" 0 "inject refused"
expect_eq "$(cat "$MOCK_STATE/ns")" "" "foreign namespace not labelled"
"$R/scenarios/coredns-broken/reset.sh" || true
[[ -e "$MOCK_STATE/ns" ]] || fail "reset deleted a namespace the lab did not create"
ok "reset left the foreign namespace alone"
expect_eq "$(corefile_sha)" "$ORIG_SHA" "CoreDNS untouched"
