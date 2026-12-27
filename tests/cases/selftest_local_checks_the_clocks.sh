#!/usr/bin/env bash
# selftest-local.sh must stop before syncing or testing when a VM's clock is off
# (seen on 2026-12-27: 76 minutes behind). Regression: it only showed as tar
# warnings, and every run ID had the wrong time.
source "$(dirname "$0")/_lib.sh"
export REPORT_DIR="$MOCK_STATE/reports" MOCK_SELFTEST="kubelet-down:pass"
cd "$R" || exit 1
rc=0; out="$(MOCK_CLOCK_BEHIND=4567 scripts/selftest-local.sh --no-sync kubelet-down 2>&1)" || rc=$?
expect_eq "$rc" 2 "it stops: $out"
grep -q "clock of controlplane is 456[78]s behind" <<<"$out" || fail "unexpected output: $out"
[[ ! -e "$MOCK_STATE/selftest-calls" ]] || fail "a scenario was tested"
ok "nothing was tested"
rc=0; scripts/selftest-local.sh --no-sync kubelet-down >/dev/null 2>&1 || rc=$?
expect_eq "$rc" 0 "with the clocks in time it runs"
