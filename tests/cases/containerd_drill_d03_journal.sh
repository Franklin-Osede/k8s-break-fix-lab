#!/usr/bin/env bash
# Lab 3 drill, step D03 (what the kubelet says), against a fake kubelet journal.
# The error line has the shape captured on the real cluster on 2026-12-22
# (kubelet v1.37.2, containerd stopped). D03 must:
#   1. pass on a line written after containerd stopped,
#   2. fail when the only such line is older than the stop (earlier injection),
#   3. fail when journalctl fails, also after printing a valid line,
#   4. fail when the stop time is unknown ("could not look" is not evidence).
source "$(dirname "$0")/_lib.sh"
export MOCK_JOURNAL="$MOCK_STATE/journal"
stop=$(($(date +%s) - 60))
export MOCK_CONTAINERD_STOPPED="@${stop}"

iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
err_line() { # <epoch>: the real kubelet error while containerd is down
  printf '%s kubelet[683480]: E1222 23:53:05.104693  683480 remote_runtime.go:435] "ListPodSandbox with filter from runtime service failed" err="rpc error: code = Unavailable desc = connection error: desc = \\"transport: Error while dialing: dial unix /var/run/containerd/containerd.sock: connect: no such file or directory\\"" filter=""\n' "$(iso "$1")"
}

# Runs the diagnose phase and prints the PASS/FAIL lines of step D03.
d03() {
  local run_dir
  run_dir="$(mktemp -d)"
  RUN_DIR="$run_dir" "$R/scenarios/containerd-down/drill.sh" diagnose node01 >/dev/null 2>&1 || true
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

# 1. A line 5s after the stop (and an older one): pass.
{ err_line $((stop - 600)); err_line $((stop + 5)); } >"$MOCK_JOURNAL"
expect_d03 PASS "D03 passes on the error written after containerd stopped"

# 2. Only a line from before the stop: fail.
err_line $((stop - 600)) >"$MOCK_JOURNAL"
expect_d03 FAIL "D03 fails when the only error is older than the stop"

# 3. journalctl fails, with or without printing the valid line first: fail.
err_line $((stop + 5)) >"$MOCK_JOURNAL"
MOCK_JOURNAL_FAIL=1 expect_d03 FAIL "D03 fails when journalctl fails"
MOCK_JOURNAL_FAIL=partial expect_d03 FAIL "D03 fails when journalctl fails after printing a valid line"

# 4. Unknown stop time: fail.
MOCK_CONTAINERD_STOPPED="" expect_d03 FAIL "D03 fails when the stop time is unknown"
MOCK_CONTAINERD_STOPPED="n/a" expect_d03 FAIL "D03 fails when the stop time is n/a"
