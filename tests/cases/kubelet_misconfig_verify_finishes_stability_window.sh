#!/usr/bin/env bash
# Lab 2: verify.sh needs the node healthy for VERIFY_STABLE seconds. A node
# that became healthy just before the deadline must get to finish that window
# instead of being reported "not fixed" while healthy.
source "$(dirname "$0")/_lib.sh"
rc=0; VERIFY_TIMEOUT=0 VERIFY_STABLE=5 "$R/scenarios/kubelet-misconfig/verify.sh" || rc=$?
expect_eq "$rc" 0 "healthy node is RECOVERED even when the window starts at the deadline"
