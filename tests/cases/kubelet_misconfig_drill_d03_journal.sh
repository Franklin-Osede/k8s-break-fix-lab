#!/usr/bin/env bash
# Lab 2 drill, step D03 (why the kubelet fails), after a real inject.sh on the
# fake node, against a fake kubelet journal. The error line has the shape
# captured on the real cluster on 2026-12-21 (kubelet v1.37.2). D03 must:
#   1. pass on a line written after the config swap but BEFORE the lab state
#      became "active" (inject waits ~48s for NotReady on the real cluster),
#   2. fail when the only such line is older than the swap (earlier injection),
#   3. fail when the line names another missing file, not the configured path,
#   4. fail when journalctl itself fails ("could not look" is not evidence),
#   5. fail when journalctl prints a valid line and then fails,
#   6. fail when the swap time is not recorded on the node.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 MOCK_JOURNAL="$MOCK_STATE/journal"
REC="$MOCK_STATE/root/var/lib/k8s-break-fix/kubelet-misconfig"

seed_kubelet_config
"$R/scenarios/kubelet-misconfig/inject.sh" >/dev/null 2>&1 || fail "inject failed"
broken="$(awk '$1 == "clientCAFile:" {print $2; exit}' "$KUBELET_CONFIG")"
[[ "$broken" == *ca.crtx ]] || fail "config not broken by inject (clientCAFile: $broken)"
[[ -f "$REC/swapped_at" ]] || fail "inject did not record swapped_at"
swap="$(date -u -d "$(cat "$REC/swapped_at")" +%s)" || fail "swapped_at is not a date: $(cat "$REC/swapped_at")"
ok "inject recorded swapped_at ($(cat "$REC/swapped_at"))"

iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
err_line() { # <epoch> <path>: the real kubelet error for that path
  printf '%s kubelet[504810]: E1221 16:07:10.843058  504810 run.go:72] "command failed" err="failed to run Kubelet: open %s: no such file or directory"\n' "$(iso "$1")" "$2"
}
# The lab state turns "active" ~60s after the swap, as on the real cluster.
sed -i "s/^timestamp=.*/timestamp=$(iso $((swap + 60)))/" "$STATE_FILE"

# Runs the diagnose phase and prints the PASS/FAIL lines of step D03.
d03() {
  local run_dir
  run_dir="$(mktemp -d)"
  RUN_DIR="$run_dir" "$R/scenarios/kubelet-misconfig/drill.sh" diagnose node01 >/dev/null 2>&1 || true
  awk '/^### D03/{on=1; next} /^### /{on=0} on && /^- (PASS|FAIL):/' "$run_dir/transcript.md"
}
expect_d03() { # <PASS|FAIL> <description>
  local out
  out="$(d03)"
  [[ -n "$out" ]] || fail "$2: D03 printed no result"
  if [[ "$1" == PASS ]]; then
    ! grep -q '^- FAIL:' <<<"$out" && grep -q '^- PASS:' <<<"$out" || fail "$2: $out"
  else
    grep -q '^- FAIL:' <<<"$out" || fail "$2: $out"
  fi
  ok "$2"
}

# 1. Line 5s after the swap (before "active"), plus an old one: pass.
{ err_line $((swap - 120)) "$broken"; err_line $((swap + 5)) "$broken"; } >"$MOCK_JOURNAL"
expect_d03 PASS "D03 passes on the error written between the swap and the state becoming active"

# 2. Only a line from before the swap: fail.
err_line $((swap - 120)) "$broken" >"$MOCK_JOURNAL"
expect_d03 FAIL "D03 fails when the only error is older than the swap"

# 3. After the swap, but another missing file: fail.
err_line $((swap + 5)) /var/lib/kubelet/pki/kubelet.crt >"$MOCK_JOURNAL"
expect_d03 FAIL "D03 fails when the error names another file"

# 4. journalctl fails (the journal has a valid line): fail.
err_line $((swap + 5)) "$broken" >"$MOCK_JOURNAL"
MOCK_JOURNAL_FAIL=1 expect_d03 FAIL "D03 fails when journalctl fails"

# 5. journalctl prints the valid line, then fails: fail.
MOCK_JOURNAL_FAIL=partial expect_d03 FAIL "D03 fails when journalctl fails after printing a valid line"

# 6. No swap time recorded on the node: fail.
rm -f "$REC/swapped_at"
expect_d03 FAIL "D03 fails when swapped_at is missing"
