#!/usr/bin/env bash
# Lab 4: the clean check of the drill. Absent or empty records are clean; left
# records, or a folder that cannot be listed, are not. Regression: a failed ls
# counted as empty (same as Lab 11).
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
seed_apiserver_manifest
LAB4="$R/scenarios/kube-apiserver-misconfig"
export RUN_DIR="$HOME/run"; mkdir -p "$RUN_DIR" "$HOME/bin" "$MOCK_STATE/root/var/lib"
rec="$MOCK_STATE/root/var/lib/k8s-break-fix/kube-apiserver-misconfig"
cat >"$HOME/bin/sudo" <<SH
#!/bin/bash
[[ "\$1" != -n ]] || shift
a=(); for x in "\$@"; do x="\${x//\/var\/lib/$MOCK_STATE/root/var/lib}"; a+=("\${x//\/etc\/kubernetes/$MOCK_STATE/root/etc/kubernetes}"); done
exec "\${a[@]}"
SH
cat >"$HOME/bin/ls" <<SH
#!/bin/bash
if [[ -n "\${LS_FAIL:-}" && "\$*" == *kube-apiserver-misconfig* ]]; then echo "ls: reading directory: Input/output error" >&2; exit 2; fi
exec /usr/bin/ls "\$@"
SH
chmod +x "$HOME/bin/sudo" "$HOME/bin/ls"
export PATH="$HOME/bin:$PATH"
clean() { : >"$RUN_DIR/transcript.md"; rc=0; "$LAB4/drill.sh" clean >/dev/null 2>&1 || rc=$?; }
clean; expect_eq "$rc" 0 "absent folder: $(cat "$RUN_DIR/transcript.md")"
mkdir -p "$rec"; clean; expect_eq "$rc" 0 "empty folder"
export LS_FAIL=1; clean; expect_eq "$rc" 1 "a folder that cannot be listed is not clean"
grep -q "FAIL: no injection records" "$RUN_DIR/transcript.md" || fail "another check failed: $(cat "$RUN_DIR/transcript.md")"
unset LS_FAIL; touch "$rec/injected.sha256"; clean; expect_eq "$rc" 1 "a record left is not clean"
