#!/usr/bin/env bash
# Helpers for test cases. Sourced by each case.
# R and ORIG_SHA are used by the cases that source this file.
# shellcheck disable=SC2034
set -euo pipefail
R="${LAB_ROOT_DIR}"
STATE_FILE="$HOME/.k8s-break-fix/state"

# A kubeadm-style Corefile with the cluster.local zone.
seed_corefile() {
  printf '%s' '.:53 {
    errors
    kubernetes cluster.local in-addr.arpa ip6.arpa {
       pods insecure
       fallthrough in-addr.arpa ip6.arpa
    }
    forward . /etc/resolv.conf
    reload
}
' >"$MOCK_STATE/Corefile"
  ORIG_SHA="$(corefile_sha)"
}
corefile_sha() { sha256sum <"$MOCK_STATE/Corefile" | awk '{print $1}'; }
state_status() { sed -n 's/^status=//p' "$STATE_FILE" 2>/dev/null; }

ok() { printf 'ok: %s\n' "$*"; }
fail() {
  printf 'FAILED: %s\n' "$*"
  exit 1
}
expect_eq() { [[ "$1" == "$2" ]] || fail "$3 (got '$1', expected '$2')"; ok "$3"; }
expect_ne() { [[ "$1" != "$2" ]] || fail "$3 (got '$1')"; ok "$3"; }

# A node-side filesystem for Lab 2 (used with MOCK_SSH_EXEC=1): a kubelet
# config whose clientCAFile points to an existing CA file under the mock root.
seed_kubelet_config() {
  local root="$MOCK_STATE/root"
  mkdir -p "$root/var/lib/kubelet" "$root/etc/kubernetes/pki"
  echo "fake CA" >"$root/etc/kubernetes/pki/ca.crt"
  printf 'authentication:\n  x509:\n    clientCAFile: %s\nauthorization:\n  mode: Webhook\n' \
    "$root/etc/kubernetes/pki/ca.crt" >"$root/var/lib/kubelet/config.yaml"
  KUBELET_CONFIG="$root/var/lib/kubelet/config.yaml"
  CONFIG_SHA="$(sha256sum <"$KUBELET_CONFIG" | awk '{print $1}')"
}
lab2_records() { ls "$MOCK_STATE/root/var/lib/k8s-break-fix/kubelet-misconfig/" 2>/dev/null | tr '\n' ' '; }
