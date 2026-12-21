#!/usr/bin/env bash
# Lab 2: the kubelet crash-loops within seconds, but the node stays Ready for a
# while. inject.sh must not mark the scenario active until the node is NotReady.
source "$(dirname "$0")/_lib.sh"
export MOCK_SSH_EXEC=1
seed_kubelet_config
rc=0; MOCK_NODE_READY=True MOCK_KUBELET=activating "$R/scenarios/kubelet-misconfig/inject.sh" || rc=$?
expect_ne "$rc" 0 "inject fails while the node is still Ready"
expect_ne "$(state_status)" active "scenario not marked active"
"$R/scenarios/kubelet-misconfig/reset.sh" >/dev/null || true
expect_eq "$(sha256sum <"$KUBELET_CONFIG" | awk '{print $1}')" "$CONFIG_SHA" "reset restored the original config"
