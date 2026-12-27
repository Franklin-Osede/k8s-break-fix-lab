#!/usr/bin/env bash
# selftest.sh: when inject.sh refuses in its pre-checks (here: node01 is
# NotReady, so kubelet-down refuses), nothing was changed, so the emergency
# reset must NOT run: it would start a kubelet somebody else stopped.
# Regression: the emergency reset ran after any failed Injection stage.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_NODE_READY=False "$R/scripts/selftest.sh" kubelet-down node01 2>&1)" || rc=$?
expect_ne "$rc" 0 "the self-test fails"
grep -qE 'Injection +FAIL' <<<"$out" || fail "injection did not fail as set up: $out"
grep -qE 'Emergency reset +SKIPPED' <<<"$out" || fail "emergency reset was not skipped: $out"
report="$(sed -n 's/^Report: //p' <<<"$out" | tail -1)"
[[ -f "$report" ]] || fail "no report: $out"
! grep -q 'scenarios/kubelet-down/reset.sh' "$report" || fail "reset.sh ran: $(grep -n reset.sh "$report")"
ok "reset.sh never ran"
grep -q 'inject.sh refused in its pre-checks and changed nothing' "$report" || fail "report does not explain the skip"
ok "the report explains why"
