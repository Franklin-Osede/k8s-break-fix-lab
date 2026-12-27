#!/usr/bin/env bash
# Lab 10: the drill runs its commands with bash -c, so the text of the cluster's
# annotation must never get into them. Regression: F01 pasted the annotation
# into the command, and a quote in it ran whatever followed.
source "$(dirname "$0")/_lib.sh"
"$R/scenarios/kube-proxy-broken/inject.sh" >/dev/null 2>&1 || fail "inject failed"
printf "x'; touch '%s/pwned'; echo '_g2" "$MOCK_STATE" >"$MOCK_STATE/proxy-owner"
export RUN_DIR="$MOCK_STATE/run"; mkdir -p "$RUN_DIR"
rc=0; "$R/scenarios/kube-proxy-broken/drill.sh" fix node01 >/dev/null 2>&1 || rc=$?
[[ ! -e "$MOCK_STATE/pwned" ]] || fail "the annotation's text was executed"
ok "the annotation's text was not executed"
expect_ne "$rc" 0 "the drill's fix fails"
[[ -e "$MOCK_STATE/proxy-affinity" ]] || fail "affinity removed with a foreign mark"
ok "affinity kept"
