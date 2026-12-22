#!/usr/bin/env bash
# Lab 9: reset.sh only undoes exactly the injected probe path (/healthz). A
# manual fix with another valid path (/index.html) is left untouched.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/readiness-probe-failing/inject.sh"
printf '/index.html' >"$MOCK_STATE/probe-path"
out="$("$R/scenarios/readiness-probe-failing/reset.sh" 2>&1)"
grep -q "not the injected one (/index.html); left untouched" <<<"$out" || fail "unexpected output: $out"
ok "reset says the manual fix is left untouched"
expect_eq "$(cat "$MOCK_STATE/probe-path")" /index.html "the manual fix is kept"
expect_eq "$(state_status)" recovered "state recovered"
