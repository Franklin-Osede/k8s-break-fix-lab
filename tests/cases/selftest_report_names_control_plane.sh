#!/usr/bin/env bash
# selftest.sh: a control-plane scenario (Lab 4) runs on this machine, not on
# the default worker, and the report must name that node. (Here inject refuses,
# because this machine is not the fake cluster's control plane; the report is
# written all the same.) Regression: the report said node01.
source "$(dirname "$0")/_lib.sh"
out="$("$R/scripts/selftest.sh" kube-apiserver-misconfig 2>&1)" || true
report="$(sed -n 's/^Report: //p' <<<"$out" | tail -1)"
[[ -f "$report" ]] || fail "no report: $out"
expect_eq "$(sed -n 's/^- Target node: //p' "$report")" "$(hostname)" "the report names the control-plane machine"
