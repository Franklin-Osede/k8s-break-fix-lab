#!/usr/bin/env bash
# Lab 11: web changes while verify waits for the scheduler. It must look at web
# again before it says recovered, within the same deadline. Regression: a web
# scaled to one, or no longer ready, was "recovered" (Codex, e0b26aa).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
sed -i 's|/kube-scheduler\.conf|/scheduler.conf|' "$SCHEDULER_MANIFEST"
for args in "--once" ""; do
  for case in scale:1 unready:1 api:2; do
    echo 2 >"$MOCK_STATE/web-replicas"; rm -f "$MOCK_STATE/web-drift"
    start=$SECONDS
    # shellcheck disable=SC2086  # $args is one option or nothing
    rc=0; out="$(MOCK_WEB_DRIFT=${case%:*} "$LAB11/verify.sh" $args controlplane 2>&1)" || rc=$?
    expect_eq "$rc" "${case#*:}" "verify ${args:-(waiting)}, ${case%:*}: $out"
    expect_eq "$(state_status)" active "state untouched"
    ((SECONDS - start < 15)) || fail "the deadline was not kept: $((SECONDS - start))s"
  done
done
# Unready only once, while the scheduler is checked: the next look recovers.
echo 2 >"$MOCK_STATE/web-replicas"; rm -f "$MOCK_STATE"/web-drift*
rc=0; out="$(MOCK_WEB_DRIFT=blip VERIFY_TIMEOUT=20 "$LAB11/verify.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "web ready again before the deadline is recovered: $out"
[[ -e "$MOCK_STATE/web-drifted" ]] || fail "test setup: web never drifted"
expect_eq "$(state_status)" recovered "state recovered"
