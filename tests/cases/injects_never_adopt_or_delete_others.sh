#!/usr/bin/env bash
# Labs 5, 7 and 10 create their workload exclusively (kubectl create, as Labs 6, 8 and
# 9), and Lab 7 replaces only pods of the CoreDNS Deployment. Regression: apply could
# change an object somebody else made, and any pod with CoreDNS's label was deleted.
source "$(dirname "$0")/_lib.sh"
seed_corefile
mkdir -p "$HOME/bin"
printf '#!/bin/bash\necho "$*" >>"$MOCK_STATE/calls"\n[[ "$1" != apply ]] || exit 1\nexec "%s/tests/mocks/kubectl" "$@"\n' "$R" >"$HOME/bin/kubectl"
chmod +x "$HOME/bin/kubectl"
for lab in cni-cross-node coredns-broken kube-proxy-broken; do
  export MOCK_SSH_EXEC=0
  [[ "$lab" != cni-cross-node ]] || export MOCK_SSH_EXEC=1
  rc=0; out="$(PATH="$HOME/bin:$PATH" "$R/scenarios/$lab/inject.sh" 2>&1)" || rc=$?
  expect_eq "$rc" 0 "$lab: no apply needed: $out"
  "$R/scenarios/$lab/reset.sh" >/dev/null 2>&1 || fail "$lab: reset failed"
done
grep 'delete pod -l k8s-app=kube-dns' "$MOCK_STATE/calls" | grep -q pod-template-hash || fail "Lab 7 deletes by k8s-app alone"
ok "Lab 7 deletes only pods of the Deployment"
