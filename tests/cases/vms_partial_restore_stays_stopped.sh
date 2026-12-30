#!/usr/bin/env bash
# setup/vms.sh: a restore that fails halfway must not start the VMs, which would mix a
# restored control plane with workers that were not. Regression: it started them.
source "$(dirname "$0")/_lib.sh"
mkdir -p "$HOME/bin"
cat >"$HOME/bin/multipass" <<SH
#!/bin/bash
echo "\$*" >>"$MOCK_STATE/multipass-log"
[[ "\$1" != restore || "\$*" != *"\${FAIL_ON:-none}."* ]]
SH
chmod +x "$HOME/bin/multipass"
restore() { : >"$MOCK_STATE/multipass-log"; rc=0; out="$(PATH="$HOME/bin:$PATH" "$R/setup/vms.sh" restore clean 2>&1)" || rc=$?; }
export FAIL_ON=node01
restore; expect_eq "$rc" 2 "restore fails: $out"
! grep -q '^start' "$MOCK_STATE/multipass-log" || fail "the VMs were started"
grep -q "Restored so far: controlplane" <<<"$out" || fail "it does not say what was restored: $out"
unset FAIL_ON
restore; expect_eq "$rc" 0 "the same restore again: $out"
grep -q '^start controlplane node01 node02' "$MOCK_STATE/multipass-log" || fail "the VMs were not started"
