#!/usr/bin/env bash
# Lab 2: reset.sh removes its records in the order injected.sha256,
# config.yaml.orig, swapped_at. If that removal is interrupted (rm stopped
# between files), the records left must never block the next inject:
#   A. swapped_at alone (orphan)          -> reset removes it
#   B. config.yaml.orig + swapped_at, with the original config in place
#                                         -> reset removes both
# After each, inject must start (not exit 5) and a reset must leave the
# original config and no records.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=1
REC="$MOCK_STATE/root/var/lib/k8s-break-fix/kubelet-misconfig"
seed_kubelet_config

after_orphan() { # <label>
  "$R/scenarios/kubelet-misconfig/reset.sh" >/dev/null 2>&1 || true
  expect_eq "$(lab2_records)" "" "$1: reset leaves no records"
  rc=0; "$R/scenarios/kubelet-misconfig/inject.sh" >/dev/null 2>&1 || rc=$?
  expect_eq "$rc" 0 "$1: the next inject starts"
  "$R/scenarios/kubelet-misconfig/reset.sh" >/dev/null 2>&1 || true
  expect_eq "$(sha256sum <"$KUBELET_CONFIG" | awk '{print $1}')" "$CONFIG_SHA" "$1: original config after the next reset"
  expect_eq "$(lab2_records)" "" "$1: no records after the next reset"
}

# A. Only swapped_at left.
mkdir -p "$REC"
date -u '+%Y-%m-%d %H:%M:%S UTC' >"$REC/swapped_at"
after_orphan "swapped_at alone"

# B. Inject, the config restored, then the removal stopped after injected.sha256.
"$R/scenarios/kubelet-misconfig/inject.sh" >/dev/null 2>&1 || fail "inject failed"
cp "$REC/config.yaml.orig" "$KUBELET_CONFIG"
rm -f "$REC/injected.sha256"
expect_eq "$(lab2_records)" "config.yaml.orig swapped_at " "B starts with config.yaml.orig + swapped_at"
after_orphan "config.yaml.orig + swapped_at"
