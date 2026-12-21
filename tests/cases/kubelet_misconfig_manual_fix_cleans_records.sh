#!/usr/bin/env bash
# Lab 2: the config is fixed by hand back to the original. reset.sh must
# recognise it, remove its records and be a clean no-op the second time,
# instead of warning "changed since the injection" on every run.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=1
seed_kubelet_config
"$R/scenarios/kubelet-misconfig/inject.sh"
grep -q 'ca.crtx$' "$KUBELET_CONFIG" || fail "config not broken by inject"
sed -i 's|ca\.crtx$|ca.crt|' "$KUBELET_CONFIG"        # the manual fix
expect_eq "$(sha256sum <"$KUBELET_CONFIG" | awk '{print $1}')" "$CONFIG_SHA" "manual fix restores the original bytes"
"$R/scenarios/kubelet-misconfig/reset.sh"
expect_eq "$(lab2_records)" "" "records removed after a manual fix"
rc=0; out="$("$R/scenarios/kubelet-misconfig/reset.sh" 2>&1)" || rc=$?
expect_eq "$rc" 0 "second reset exits 0"
grep -q "Nothing to restore" <<<"$out" || fail "second reset is not a no-op: $out"
ok "second reset is a no-op"
