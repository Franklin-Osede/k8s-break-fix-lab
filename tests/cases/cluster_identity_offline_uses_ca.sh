#!/usr/bin/env bash
# While the API server is down (Lab 4), reset and verify must still prove they
# talk to the lab cluster. require_lab_context then compares the kubeconfig's
# cluster CA with the fingerprint recorded while the API answered:
#   1. API up: the UID check registers the cluster and its CA fingerprint,
#   2. API down, same CA: accepted,
#   3. API down, another CA: refused,
#   4. API down, no CA fingerprint recorded yet: refused (never trust blindly).
source "$(dirname "$0")/_lib.sh"
ctx() { bash -c "source '$R/scripts/lib.sh'; require_lab_context && echo ok" 2>&1; }

out="$(ctx)"; grep -q '^ok$' <<<"$out" || fail "API up: $out"
expect_eq "$(cat "$HOME/.k8s-break-fix/cluster-uid")" uid-lab-cluster "UID registered"
[[ -s "$HOME/.k8s-break-fix/cluster-ca-sha256" ]] || fail "no CA fingerprint recorded"
ok "CA fingerprint recorded while the API answered"

out="$(API=down ctx)"; grep -q '^ok$' <<<"$out" || fail "API down, same CA refused: $out"
ok "API down: the recorded CA fingerprint identifies the lab cluster"

out="$(API=down MOCK_CA_DATA=YW5vdGhlci1jYQ== ctx)" && fail "API down, another CA accepted: $out"
grep -q "not the registered lab cluster" <<<"$out" || fail "unexpected message: $out"
ok "API down: another CA is refused"

rm -f "$HOME/.k8s-break-fix/cluster-ca-sha256"
out="$(API=down ctx)" && fail "API down without a recorded CA accepted: $out"
ok "API down without a recorded CA fingerprint: refused"
