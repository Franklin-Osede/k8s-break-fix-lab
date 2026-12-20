#!/usr/bin/env bash
# scripts/selftest-local.sh must stop at the first scenario that fails, keep
# that run's report, and never run the scenarios after it.
source "$(dirname "$0")/_lib.sh"
export REPORT_DIR="$MOCK_STATE/reports"
cd "$R" || exit 1
rc=0
MOCK_SELFTEST="kubelet-down:pass cni-cross-node:fail service-no-endpoints:pass" \
  scripts/selftest-local.sh --no-sync kubelet-down cni-cross-node service-no-endpoints || rc=$?
expect_eq "$rc" 1 "exit 1 when a scenario fails"
expect_eq "$(tr '\n' ' ' <"$MOCK_STATE/selftest-calls")" "kubelet-down cni-cross-node " "stopped after the failing scenario"
grep -q 'Result: \*\*PASS\*\*' "$REPORT_DIR/report-kubelet-down.md" || fail "report of the passing run missing"
grep -q 'Result: \*\*FAIL\*\*' "$REPORT_DIR/report-cni-cross-node.md" || fail "report of the failing run not kept"
ok "both reports saved, each from its own run"
[[ ! -e "$REPORT_DIR/report-service-no-endpoints.md" ]] || fail "a scenario after the failure produced a report"
ok "no report for the scenario that never ran"
