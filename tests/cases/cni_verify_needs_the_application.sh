#!/usr/bin/env bash
# Lab 5: the task is that client reaches http://web. Traffic between nodes alone is not
# a fix, and a test pod whose IP cannot be read is an error. Regression: the first was
# accepted, and the second was reported as not fixed.
source "$(dirname "$0")/_lib.sh"
V="$R/scenarios/cni-cross-node/verify.sh"
seed_active cni-cross-node
rc=0; out="$(MOCK_WEB_DOWN_ONLY=1 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 1 "web does not answer: $out"
rc=0; out="$(MOCK_POD_IP_FAIL=1 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 2 "no pod IP: $out"
rc=0; out="$("$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "both work: $out"
rm "$MOCK_STATE/ns"
rc=0; out="$(MOCK_WEB_DOWN_ONLY=1 "$V" --once 2>&1)" || rc=$?
expect_eq "$rc" 0 "after a reset there is no web to ask: $out"
