#!/usr/bin/env bash
# Regression (found on the real cluster): the Corefile fixed by hand is the
# original except for the final newline. reset.sh must treat it as "fixed by
# hand", clean its records and exit 0, not leave them with a warning.
source "$(dirname "$0")/_lib.sh"
seed_corefile
"$R/scenarios/coredns-broken/inject.sh"
# The manual fix: original content, no final newline.
sed 's/kubernets cluster\.local /kubernetes cluster.local /' "$MOCK_STATE/Corefile" | head -c -1 >"$MOCK_STATE/Corefile.new"
mv "$MOCK_STATE/Corefile.new" "$MOCK_STATE/Corefile"
"$R/scenarios/coredns-broken/reset.sh"
rc=0; "$R/scenarios/coredns-broken/reset.sh" || rc=$?
expect_eq "$rc" 0 "second reset is a clean no-op"
[[ ! -e "$HOME/.k8s-break-fix/coredns-broken/injected.sha256" ]] || fail "injection records left behind"
ok "records removed"
