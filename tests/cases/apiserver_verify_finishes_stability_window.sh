#!/usr/bin/env bash
# Lab 4: a healthy API server gets to finish its stability window at the
# deadline. Regression: verify said NOT FIXED while every check passed.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(VERIFY_TIMEOUT=0 VERIFY_STABLE=1 "$R/scenarios/kube-apiserver-misconfig/verify.sh" controlplane)" || rc=$?
expect_eq "$rc" 0 "a healthy API server is recovered: $out"
