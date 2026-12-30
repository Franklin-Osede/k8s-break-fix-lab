#!/usr/bin/env bash
# Lab 8: ports are optional in a container, so a number that works is a valid fix
# without them. A selector that new pods will not match is not a fix, although the
# Service works now. Regression: the first was refused and the second accepted.
source "$(dirname "$0")/_lib.sh"
V="$R/scenarios/service-wrong-targetport/verify.sh"
seed_active service-wrong-targetport
rc=0; out="$(MOCK_EXTRA_SELECTOR=temporary=yes "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 1 "a label only the running pod has: $out"
rc=0; out="$(MOCK_NO_PORTS=1 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "no declared ports: $out"
