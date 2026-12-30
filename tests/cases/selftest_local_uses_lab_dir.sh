#!/usr/bin/env bash
# selftest-local.sh runs the copy that sync.sh wrote. Regression: with LAB_DIR set, it
# synced one directory and tested another.
source "$(dirname "$0")/_lib.sh"
export REPORT_DIR="$HOME/reports" MOCK_SELFTEST="kubelet-down:pass"
mkdir -p "$HOME/repo/scenarios/kubelet-down"
cd "$HOME/repo" || exit 1
git init -q
LAB_DIR=/srv/other-lab "$R/scripts/selftest-local.sh" --no-sync kubelet-down >/dev/null 2>&1 || fail "selftest-local failed"
grep -q "/srv/other-lab" "$MOCK_STATE/selftest-cmds" || fail "it ran: $(cat "$MOCK_STATE/selftest-cmds")"
ok "it runs the copy in LAB_DIR"
