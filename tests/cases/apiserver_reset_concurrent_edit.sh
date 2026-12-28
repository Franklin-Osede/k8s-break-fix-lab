#!/usr/bin/env bash
# Lab 4: the manifest is edited while reset prepares the original. The edit and
# the records are kept. Regression: the rename overwrote it (same as Lab 11).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=6
seed_apiserver_manifest
LAB4="$R/scenarios/kube-apiserver-misconfig"
sha() { sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}'; }
"$LAB4/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
mkdir -p "$HOME/bin"
cat >"$HOME/bin/cp" <<SH
#!/bin/bash
/usr/bin/cp "\$@"
[[ "\$*" != *.restore ]] || echo "# edited by somebody else" >>"$APISERVER_MANIFEST"
SH
chmod +x "$HOME/bin/cp"
rc=0; out="$(PATH="$HOME/bin:$PATH" "$LAB4/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$(tail -n 1 "$APISERVER_MANIFEST")" "# edited by somebody else" "the edit is kept"
expect_eq "$rc" 1 "still broken, so not healthy: $out"
expect_eq "$(lab4_records)" "injected.sha256 kube-apiserver.yaml.orig " "records kept, no leftovers"
expect_ne "$(state_status)" recovered "state not recovered"
