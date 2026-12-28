#!/usr/bin/env bash
# Lab 4: the manifest is edited while inject prepares the broken one. The edit
# is kept and nothing is broken. Regression: the rename overwrote it.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=6
seed_apiserver_manifest
LAB4="$R/scenarios/kube-apiserver-misconfig"
sha() { sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}'; }
mkdir -p "$HOME/bin"
cat >"$HOME/bin/sha256sum" <<SH
#!/bin/bash
[[ "\${1:-}" != *k8s-break-fix-new ]] || echo "# edited by somebody else" >>"$APISERVER_MANIFEST"
exec /usr/bin/sha256sum "\$@"
SH
chmod +x "$HOME/bin/sha256sum"
rc=0; out="$(PATH="$HOME/bin:$PATH" "$LAB4/inject.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 2 "inject stops: $out"
grep -q "changed meanwhile" <<<"$out" || fail "stopped for another reason: $out"
expect_eq "$(tail -n 1 "$APISERVER_MANIFEST")" "# edited by somebody else" "the edit is kept"
expect_eq "$(grep -c -- '- --etcd-servers=' "$APISERVER_MANIFEST")" 1 "the flag is not broken"
expect_eq "$(lab4_records)" "" "no records left"
