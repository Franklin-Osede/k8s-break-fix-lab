#!/usr/bin/env bash
# A script works on a private copy of the kubeconfig, so changing the context in another
# terminal cannot send the rest of it to another cluster. Regression: every kubectl
# call read the shared kubeconfig.
source "$(dirname "$0")/_lib.sh"
sleep 0 & gone=$!; wait "$gone"
mkdir -p "$HOME/.k8s-break-fix"
echo old >"$HOME/.k8s-break-fix/kubeconfig.$gone"
seed_active kubelet-down
"$R/scripts/random.sh" check >/dev/null 2>&1 || fail "check failed"
expect_eq "$(sort -u "$MOCK_STATE/log-kubeconfig" | grep -vc '/.k8s-break-fix/kubeconfig\.')" 1 "only the call that makes the copy reads the shared one"
expect_eq "$(grep -c '^none$' "$MOCK_STATE/log-kubeconfig")" 1 "and it runs once"
[[ ! -e "$HOME/.k8s-break-fix/kubeconfig.$gone" ]] || fail "the copy of an ended process is still there"
copy="$(find "$HOME/.k8s-break-fix" -name 'kubeconfig.*')"
expect_eq "$(stat -c %a "$copy")" 600 "the copy is private"
