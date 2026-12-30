#!/usr/bin/env bash
# Labs 2 and 4: every answer is healthy, but slower than the time that was left after
# the deadline. Regression: NOT FIXED on a healthy cluster (seen on a loaded machine).
# A kubelet that keeps restarting is still not fixed, and the check still ends.
source "$(dirname "$0")/_lib.sh"
seed_scheduler_manifest
mkdir -p "$HOME/bin"
printf '#!/bin/bash\n[[ "$*" != *"get node"* && "$*" != *readyz* && "$*" != *kube-scheduler* ]] || sleep "${SLOW:-3}"\nexec "%s/tests/mocks/kubectl" "$@"\n' "$R" >"$HOME/bin/kubectl"
chmod +x "$HOME/bin/kubectl"
export PATH="$HOME/bin:$PATH"
rc=0; out="$(VERIFY_INTERVAL=1 "$R/scenarios/kubelet-misconfig/verify.sh" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "Lab 2: $out"
rc=0; out="$(SLOW=5 VERIFY_TIMEOUT=0 VERIFY_STABLE=1 "$R/scenarios/kube-apiserver-misconfig/verify.sh" controlplane 2>&1)" || rc=$?
expect_eq "$rc" 0 "Lab 4: $out"
printf '#!/bin/bash\necho "active $SECONDS$RANDOM"\n' >"$HOME/bin/ssh"
chmod +x "$HOME/bin/ssh"
start=$SECONDS
rc=0; out="$(SLOW=0 VERIFY_INTERVAL=1 VERIFY_TIMEOUT=2 VERIFY_STABLE=1 "$R/scenarios/kubelet-misconfig/verify.sh" 2>&1)" || rc=$?
expect_eq "$rc" 1 "Lab 2, the kubelet keeps restarting: $out"
((SECONDS - start < 20)) || fail "the check did not end in time"
ok "and the check ends"
