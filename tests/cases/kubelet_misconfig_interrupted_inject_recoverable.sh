#!/usr/bin/env bash
# Lab 2: the injection can be interrupted after ANY line of its node-side
# script (ssh drop, Ctrl+C, reboot). For every cut point, reset.sh must leave
# the original config.yaml, no records and no leftovers, so the next inject
# works. Regression: inject used to change config.yaml before saving
# injected.sha256; a cut in between left a broken file that reset ignored.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1 VERIFY_STABLE=1 VERIFY_INTERVAL=1 MOCK_SSH_CUT_FILE="$MOCK_STATE/cut"
seed_kubelet_config
inject="$R/scenarios/kubelet-misconfig/inject.sh"
reset="$R/scenarios/kubelet-misconfig/reset.sh"
lines="$(sed -n "/<<'REMOTE'/,/^REMOTE\$/p" "$inject" | sed '1d;$d' | wc -l)"
(( lines > 10 )) || fail "could not count the remote script lines ($lines)"
for ((n = 1; n < lines; n++)); do
  echo "$n" >"$MOCK_SSH_CUT_FILE"
  rc=0; "$inject" >/dev/null 2>&1 || rc=$?
  ((rc != 0)) || fail "cut after line $n: inject reported success"
  rc=0; out="$("$reset" 2>&1)" || rc=$?
  ((rc == 0)) || fail "cut after line $n: reset exit $rc: $out"
  expect_eq "$(sha256sum <"$KUBELET_CONFIG" | awk '{print $1}')" "$CONFIG_SHA" "cut after line $n: original config"
  expect_eq "$(lab2_records)" "" "cut after line $n: no records"
  [[ ! -e "$KUBELET_CONFIG.k8s-break-fix-new" ]] || fail "cut after line $n: staging file left"
done
ok "every one of $((lines - 1)) cut points recovers"
"$inject" >/dev/null 2>&1 || fail "full inject failed after the cut runs"
grep -q 'ca.crtx$' "$KUBELET_CONFIG" || fail "full inject did not break the config"
"$reset" >/dev/null 2>&1 || fail "reset after full inject failed"
expect_eq "$(sha256sum <"$KUBELET_CONFIG" | awk '{print $1}')" "$CONFIG_SHA" "full inject + reset restores the original"
