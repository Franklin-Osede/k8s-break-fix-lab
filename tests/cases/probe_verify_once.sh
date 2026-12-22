#!/usr/bin/env bash
# Lab 9: verify.sh --once (used by selftest.sh) answers from one observation:
# exit 1 at once while the probe is broken, without waiting VERIFY_TIMEOUT.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/readiness-probe-failing/inject.sh"
start=$SECONDS
rc=0; out="$(VERIFY_TIMEOUT=30 "$R/scenarios/readiness-probe-failing/verify.sh" --once)" || rc=$?
expect_eq "$rc" 1 "--once reports not fixed"
((SECONDS - start < 10)) || fail "--once waited $((SECONDS - start))s"
ok "--once answered without waiting"
grep -q "ready endpoints: 0, ready replicas: 0/1" <<<"$out" || fail "unexpected output: $out"
ok "it reports no ready endpoint and 0/1 ready replicas"
