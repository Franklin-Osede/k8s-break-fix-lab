#!/usr/bin/env bash
# Lab 8: "web" can resolve to 127.0.0.1 for a while after the Service is
# created (seen on the real cluster in Labs 9 and 10). A refusal there is a DNS
# answer, not this break. Regression: any failed request counted.
source "$(dirname "$0")/_lib.sh"
rc=0; out="$(MOCK_WEB_LOCALHOST=1 "$R/scenarios/service-wrong-targetport/inject.sh" 2>&1)" || rc=$?
expect_ne "$rc" 0 "inject does not accept the 127.0.0.1 refusal: $out"
expect_ne "$(state_status)" active "state is not active"
