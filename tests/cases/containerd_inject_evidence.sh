#!/usr/bin/env bash
# Lab 3: what inject.sh accepts as evidence that the node is NotReady. Only False
# or Unknown, from a kubectl that succeeded, with the
# service inactive according to an ssh that worked. Regression: a failed
# command that printed the right text was enough (Codex, 09f80e2).
source "$(dirname "$0")/_lib.sh"
INJECT="$R/scenarios/containerd-down/inject.sh"
clean() { rm -f "$STATE_FILE" "$MOCK_STATE/service-stopped"; }
refuses() { # <description> <NAME=value>...
  local what="$1"
  shift
  rc=0; out="$(env "$@" "$INJECT" 2>&1)" || rc=$?
  expect_eq "$rc" 2 "$what: inject fails: $out"
  grep -q "could not be confirmed" <<<"$out" || fail "$what: stopped for another reason: $out"
  expect_eq "$(state_status)" failed "$what: state is failed, not active"
  clean
}
refuses "Unknown, but kubectl exits 1" MOCK_NOT_READY=Unknown MOCK_NOT_READY_RC=1
refuses "False, but kubectl exits 1" MOCK_NOT_READY=False MOCK_NOT_READY_RC=1
refuses "another text" MOCK_NOT_READY=garbage
refuses "inactive, but ssh fails" MOCK_IS_ACTIVE_RC=255
for status in False Unknown; do
  rc=0; out="$(MOCK_NOT_READY=$status "$INJECT" 2>&1)" || rc=$?
  expect_eq "$rc" 0 "$status, read without errors, is evidence: $out"
  expect_eq "$(state_status)" active "$status: active"
  clean
done
