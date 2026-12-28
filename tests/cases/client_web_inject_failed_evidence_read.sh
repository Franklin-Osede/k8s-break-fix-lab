#!/usr/bin/env bash
# Labs 6, 8 and 9: kubectl prints the right UID and value, then fails. That is no
# evidence. Regression: only the text was looked at (Codex, 788bd6d).
source "$(dirname "$0")/_lib.sh"
seed_corefile
for lab in service-no-endpoints service-wrong-targetport readiness-probe-failing; do
  rm -rf "$MOCK_STATE"/ns* "$MOCK_STATE"/svc-* "$MOCK_STATE"/probe-path "$MOCK_STATE"/proxy-* "$HOME/.k8s-break-fix"
  seed_corefile
  rc=0; out="$(MOCK_EVIDENCE_RC=1 "$R/scenarios/$lab/inject.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$lab: inject fails: $out"
  grep -q "could not be confirmed\|Could not confirm" <<<"$out" || fail "$lab: stopped for another reason: $out"
  expect_eq "$(state_status)" failed "$lab: state is failed, not active"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
done
