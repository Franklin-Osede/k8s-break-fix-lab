#!/usr/bin/env bash
# Lab 2: what inject.sh accepts as evidence that the node is NotReady. Only False
# or Unknown, from a kubectl that succeeded, with the
# injected config still in place. Regression: a failed
# command that printed the right text was enough (Codex, 09f80e2).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=10 VERIFY_INTERVAL=1
seed_kubelet_config
INJECT="$R/scenarios/kubelet-misconfig/inject.sh"
clean() { "$R/scenarios/kubelet-misconfig/reset.sh" >/dev/null 2>&1 || fail "reset failed"; }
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
# Neither the config nor its record can be read: two empty checksums are not
# "the injected config".
mkdir -p "$HOME/bin"
printf '#!/bin/bash\n[[ "${1:-}" != */kubelet/config.yaml ]] || exit 1\nexec /usr/bin/sha256sum "$@"\n' >"$HOME/bin/sha256sum"
printf '#!/bin/bash\n[[ "${1:-}" != */injected.sha256 ]] || exit 1\nexec /usr/bin/cat "$@"\n' >"$HOME/bin/cat"
chmod +x "$HOME/bin/sha256sum" "$HOME/bin/cat"
refuses "the config cannot be read" PATH="$HOME/bin:$PATH"
for status in False Unknown; do
  rc=0; out="$(MOCK_NOT_READY=$status "$INJECT" 2>&1)" || rc=$?
  expect_eq "$rc" 0 "$status, read without errors, is evidence: $out"
  expect_eq "$(state_status)" active "$status: active"
  clean
done
