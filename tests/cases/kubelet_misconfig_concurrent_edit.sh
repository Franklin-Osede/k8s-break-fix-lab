#!/usr/bin/env bash
# Lab 2: config.yaml is edited while inject or reset prepares its file. The edit is
# kept. Regression: the rename overwrote it.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_INTERVAL=1
seed_kubelet_config
LAB2="$R/scenarios/kubelet-misconfig"
mkdir -p "$HOME/bin"
cat >"$HOME/bin/sha256sum" <<SH
#!/bin/bash
[[ "\${1:-}" != *k8s-break-fix-new ]] || echo "# edited by somebody else" >>"$KUBELET_CONFIG"
exec /usr/bin/sha256sum "\$@"
SH
cat >"$HOME/bin/cp" <<SH
#!/bin/bash
/usr/bin/cp "\$@" || exit
[[ -z "\${EDIT_ON_RESTORE:-}" || "\$*" != *config.yaml.orig*k8s-break-fix-new ]] || echo "# edited by somebody else" >>"$KUBELET_CONFIG"
SH
chmod +x "$HOME/bin/sha256sum" "$HOME/bin/cp"
rc=0; out="$(PATH="$HOME/bin:$PATH" "$LAB2/inject.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "inject stops: $out"
grep -q "changed meanwhile" <<<"$out" || fail "stopped for another reason: $out"
expect_eq "$(tail -n 1 "$KUBELET_CONFIG")" "# edited by somebody else" "inject keeps the edit"
grep -q 'ca.crt$' "$KUBELET_CONFIG" || fail "the config is broken"
expect_eq "$(lab2_records)" "" "no records left"
rm "$HOME/bin/sha256sum"
"$LAB2/reset.sh" >/dev/null 2>&1 || fail "reset after the refused inject"
seed_kubelet_config
"$LAB2/inject.sh" >/dev/null 2>&1 || fail "inject failed"
rc=0; EDIT_ON_RESTORE=1 PATH="$HOME/bin:$PATH" "$LAB2/reset.sh" >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 1 "reset does not call it healthy"
expect_eq "$(tail -n 1 "$KUBELET_CONFIG")" "# edited by somebody else" "reset keeps the edit"
expect_ne "$(lab2_records)" "" "the records are kept"
