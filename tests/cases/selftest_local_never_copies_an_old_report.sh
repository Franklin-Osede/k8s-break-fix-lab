#!/usr/bin/env bash
# A run that stops before producing a report must not overwrite (or replace)
# the local copy with an older report, and must count as a failure.
source "$(dirname "$0")/_lib.sh"
export REPORT_DIR="$MOCK_STATE/reports"
mkdir -p "$REPORT_DIR"
echo "previous report" >"$REPORT_DIR/report-kubelet-down.md"
cd "$R" || exit 1
rc=0
MOCK_SELFTEST="kubelet-down:noreport" scripts/selftest-local.sh --no-sync kubelet-down || rc=$?
expect_eq "$rc" 1 "a run without a report is a failure"
expect_eq "$(cat "$REPORT_DIR/report-kubelet-down.md")" "previous report" "local copy left untouched"
ls "$REPORT_DIR"/.report-* >/dev/null 2>&1 && fail "temporary file left behind"
ok "no temporary file left"
