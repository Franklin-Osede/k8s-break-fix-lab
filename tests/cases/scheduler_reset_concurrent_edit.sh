#!/usr/bin/env bash
# Lab 11: the manifest is edited while reset prepares the original. The edit and
# the records are kept. Regression: the rename overwrote it (Codex, 3f3d27c).
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
"$LAB11/inject.sh" controlplane >/dev/null 2>&1 || fail "inject failed"
mkdir -p "$HOME/bin"
cat >"$HOME/bin/cp" <<SH
#!/bin/bash
/usr/bin/cp "\$@"
[[ "\$*" != *.restore ]] || echo "# edited by somebody else" >>"$SCHEDULER_MANIFEST"
SH
chmod +x "$HOME/bin/cp"
rc=0; out="$(PATH="$HOME/bin:$PATH" "$LAB11/reset.sh" controlplane 2>&1)" || rc=$?
expect_eq "$(tail -n 1 "$SCHEDULER_MANIFEST")" "# edited by somebody else" "the edit is kept"
expect_eq "$rc" 1 "still broken, so not healthy: $out"
expect_eq "$(lab11_records)" "injected.sha256 kube-scheduler.yaml.orig " "records kept, no leftovers"
expect_ne "$(state_status)" recovered "state not recovered"
