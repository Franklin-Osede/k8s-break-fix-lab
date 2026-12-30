#!/usr/bin/env bash
# Lab 5: a transient namespace lookup failure during reset must be an error.
# Before the fix, the namespace was silently kept, verify.sh passed on its own
# probe pods and the scenario was "recovered" with its namespace still there.
source "$(dirname "$0")/_lib.sh"
mkdir -p "$HOME/.k8s-break-fix"
printf 'scenario=cni-cross-node\nnode=node01\ntimestamp=x\nstatus=active\n' >"$HOME/.k8s-break-fix/state"
scenario_label_of cni-cross-node >"$MOCK_STATE/ns"   # the scenario's namespace exists
rc=0; API_NS=down "$R/scenarios/cni-cross-node/reset.sh" || rc=$?
expect_eq "$rc" 2 "reset exits 2"
expect_ne "$(state_status)" recovered "state is not recovered"
[[ -e "$MOCK_STATE/ns" ]] && ok "namespace still there, to be cleaned by the next reset"
