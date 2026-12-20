#!/usr/bin/env bash
# Same context name, different cluster: after the lab cluster is registered
# (kube-system UID), inject must refuse any other cluster and change nothing.
source "$(dirname "$0")/_lib.sh"
seed_corefile
MOCK_CLUSTER_UID=uid-lab-cluster "$R/scenarios/coredns-broken/inject.sh" >/dev/null
MOCK_CLUSTER_UID=uid-lab-cluster "$R/scenarios/coredns-broken/reset.sh" >/dev/null
expect_eq "$(cat "$HOME/.k8s-break-fix/cluster-uid")" uid-lab-cluster "lab cluster registered"
rc=0; MOCK_CLUSTER_UID=uid-another-cluster "$R/scenarios/coredns-broken/inject.sh" || rc=$?
expect_eq "$rc" 2 "inject refuses another cluster"
expect_eq "$(corefile_sha)" "$ORIG_SHA" "CoreDNS untouched"
expect_ne "$(state_status)" active "no injection recorded"
