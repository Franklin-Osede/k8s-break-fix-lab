#!/usr/bin/env bash
# Checks whether the kube-apiserver-misconfig scenario has been fixed.
# The API server must report ready (/readyz) and serve a real request
# (listing nodes), and must STAY that way for VERIFY_STABLE seconds.
# A refused connection means "not fixed yet" (exit 1), not an error.
# Usage: ./verify.sh [--once] [node]   (default: this machine's hostname)
#   --once  observe once and answer now, no waiting, no stability window.
#           Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 180)
#        VERIFY_STABLE=<seconds>   how long it must stay healthy (default 15)
# Exit:  0 recovered | 1 not fixed | 2 error
set -euo pipefail

SCENARIO="kube-apiserver-misconfig"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-$(hostname)}"
TIMEOUT="${VERIFY_TIMEOUT:-180}"
STABLE="${VERIFY_STABLE:-15}"
INTERVAL=5

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."
[[ "$STABLE" =~ ^[0-9]+$ ]] || die "VERIFY_STABLE must be a whole number of seconds."

# Read-only, but still only ever look at the lab cluster (exits 2 otherwise).
# With the API server down, the identity is checked offline (CA fingerprint).
require_lab_context
# One lab operation at a time: no inject or reset can start while this looks at
# the cluster (reset.sh and selftest.sh already hold the lock).
lab_lock

# Returns 0 healthy | 1 not | 2 the API answers, but refuses to list the nodes for
# lack of permission: that says nothing about the repair.
api_healthy() {
  local o
  # Exit 0 AND "ok": an answer followed by an error is not healthy.
  o="$(kubectl get --raw='/readyz' --request-timeout=5s 2>/dev/null)" && [[ "$o" == ok ]] || return 1
  o="$(kubectl get nodes --request-timeout=5s 2>&1 >/dev/null)" && return 0
  [[ "$o" != *"(Forbidden)"* ]] || return 2
  return 1
}
cannot_look() {
  printf 'ERROR: the API server answers, but this user may not list the nodes, so the check proves nothing.\n' >&2
  exit 2
}

if ((ONCE == 1)); then
  look=0
  api_healthy || look=$?
  ((look != 2)) || cannot_look
  if ((look == 0)); then
    printf 'RECOVERED: the API server is ready and serves requests.\n'
    state_mark_recovered "$SCENARIO" "$NODE"
    exit 0
  fi
  printf 'NOT FIXED: the API server is not ready.\n'
  exit 1
fi

deadline=$((SECONDS + TIMEOUT))
stable_since=""
while true; do
  look=0
  api_healthy || look=$?
  if ((look == 0)); then
    [[ -n "$stable_since" ]] || stable_since=$SECONDS
    if ((SECONDS - stable_since >= STABLE)); then
      printf 'RECOVERED: the API server is ready and has kept answering for %ss.\n' "$STABLE"
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
  else
    stable_since=""
  fi

  # Out of time, but the healthy run in progress may finish its stability window,
  # as in Lab 2. One bad answer ends it.
  ((SECONDS < deadline)) || [[ -n "$stable_since" ]] || break
  sleep "$INTERVAL"
done

((look != 2)) || cannot_look
printf 'NOT FIXED: the API server did not stay ready for %ss within %ss.\n' "$STABLE" "$TIMEOUT"
printf 'If you restarted the kubelet while the API server was down and have repaired the cause since then, restart the kubelet once more.\n'
exit 1
