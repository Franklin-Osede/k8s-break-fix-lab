#!/usr/bin/env bash
# Lab 2: the request to the kubelet fails because the API server went away. That
# says nothing about the repair: an error (2), never "not fixed" (1).
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_KUBELET_API=lost VERIFY_STABLE=1 "$R/scenarios/kubelet-misconfig/verify.sh" 2>&1)" || rc=$?
expect_eq "$rc" 2 "an unreachable API server is an error: $out"
