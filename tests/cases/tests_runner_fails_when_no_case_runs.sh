#!/usr/bin/env bash
# tests/run.sh must fail when no case matches: zero tests run is never green.
source "$(dirname "$0")/_lib.sh"
rc=0; "$R/tests/run.sh" zz_no_such_case_zz >/dev/null 2>&1 || rc=$?
expect_ne "$rc" 0 "zero cases run is a failure"
