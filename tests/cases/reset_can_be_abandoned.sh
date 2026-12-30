#!/usr/bin/env bash
# Labs 6, 8 and 9: another wrong edit keeps the namespace on every reset. With
# K8S_BREAK_FIX_ABANDON=1 the user gives up and it is deleted, but only the recorded
# one. Regression: the only way out was to finish the exercise.
source "$(dirname "$0")/_lib.sh"
for lab in service-no-endpoints service-wrong-targetport readiness-probe-failing; do
  seed_active "$lab"
  rc=0; out="$(WEB_ALWAYS_DOWN=1 "$R/scenarios/$lab/reset.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 1 "$lab: a plain reset keeps it"
  [[ -e "$MOCK_STATE/ns" ]] || fail "$lab: namespace deleted"
  grep -q "K8S_BREAK_FIX_ABANDON=1" <<<"$out" || fail "$lab: no way out printed: $out"
  printf uid-of-somebody-else >"$MOCK_STATE/ns-uid"
  rc=0; WEB_ALWAYS_DOWN=1 K8S_BREAK_FIX_ABANDON=1 "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || rc=$?
  expect_eq "$rc" 2 "$lab: somebody else's namespace is never abandoned"
  [[ -e "$MOCK_STATE/ns" ]] || fail "$lab: foreign namespace deleted"
  rm "$MOCK_STATE/ns-uid"
  rc=0; WEB_ALWAYS_DOWN=1 K8S_BREAK_FIX_ABANDON=1 "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || rc=$?
  expect_eq "$rc" 0 "$lab: giving up"
  [[ ! -e "$MOCK_STATE/ns" ]] || fail "$lab: namespace still there"
  expect_eq "$(state_status)" recovered "$lab: ready for the next one"
done
