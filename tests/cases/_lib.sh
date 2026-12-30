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
# The label value lib.sh gives the namespace of a scenario.
scenario_label_of() { printf 's-%s' "$(printf '%s' "$1" | sha256sum | cut -c1-12)"; }
# As if inject.sh had finished: the state, and for the client/web scenarios the
# namespace with its label and recorded UID. No cluster change is made.
seed_active() { # <scenario> [node]
  mkdir -p "$HOME/.k8s-break-fix"
  printf 'scenario=%s\nnode=%s\ntimestamp=x\nstatus=active\n' "$1" "${2:-node01}" >"$STATE_FILE"
  case "$1" in kubelet-* | containerd-down | kube-apiserver-misconfig) return 0 ;; esac
  scenario_label_of "$1" >"$MOCK_STATE/ns"
  echo uid-ns-1 >"$HOME/.k8s-break-fix/namespace-uid"
}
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
seed_apiserver_manifest() {
  local root="$MOCK_STATE/root"
  mkdir -p "$root/etc/kubernetes/manifests"
  printf 'apiVersion: v1\nkind: Pod\nmetadata:\n  name: kube-apiserver\nspec:\n  containers:\n  - command:\n    - kube-apiserver\n    - --advertise-address=192.0.2.10\n    - --etcd-servers=https://127.0.0.1:2379\n    image: registry.k8s.io/kube-apiserver:v1.37.2\n' \
    >"$root/etc/kubernetes/manifests/kube-apiserver.yaml"
  chmod 600 "$root/etc/kubernetes/manifests/kube-apiserver.yaml"
  APISERVER_MANIFEST="$root/etc/kubernetes/manifests/kube-apiserver.yaml"
  APISERVER_SHA="$(sha256sum <"$APISERVER_MANIFEST" | awk '{print $1}')"
}
lab4_records() { ls -A "$MOCK_STATE/root/var/lib/k8s-break-fix/kube-apiserver-misconfig/" 2>/dev/null | tr '\n' ' '; }
# Lab 11. The fake ssh maps /etc/kubernetes/ in the scripts it runs, so the
# paths inside this manifest are the mapped ones too.
seed_scheduler_manifest() {
  local root="$MOCK_STATE/root"
  mkdir -p "$root/etc/kubernetes/manifests"
  SCHEDULER_MANIFEST="$root/etc/kubernetes/manifests/kube-scheduler.yaml"
  printf 'apiVersion: v1\nkind: Pod\nmetadata:\n  name: kube-scheduler\nspec:\n  containers:\n  - command:\n    - kube-scheduler\n    - --authentication-kubeconfig=%s\n    - --kubeconfig=%s\n    - --leader-elect=true\n' \
    "$root/etc/kubernetes/scheduler.conf" "$root/etc/kubernetes/scheduler.conf" >"$SCHEDULER_MANIFEST"
  chmod 600 "$SCHEDULER_MANIFEST"
  SCHEDULER_SHA="$(scheduler_sha)"
  LAB11="$R/scenarios/kube-scheduler-misconfig"
  export MOCK_SSH_EXEC=1 VERIFY_STABLE=0 VERIFY_TIMEOUT=2 INJECT_TIMEOUT=3
}
scheduler_sha() { sha256sum <"$SCHEDULER_MANIFEST" | awk '{print $1}'; }
lab11_records() { ls -A "$MOCK_STATE/root/var/lib/k8s-break-fix/kube-scheduler-misconfig/" 2>/dev/null | tr '\n' ' '; }
