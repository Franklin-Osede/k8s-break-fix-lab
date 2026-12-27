#!/usr/bin/env bash
# Checks whether the coredns-broken scenario has been fixed.
# All required, twice in a row:
#   1. from client, the full name web.break-fix-app.svc.cluster.local resolves,
#   2. from client, http://web returns the nginx page,
#   3. the CoreDNS Deployment has at least one available replica.
# Usage: ./verify.sh [--once] [node]   (default node: node01; kept for a common interface)
#   --once  observe once and answer now, no waiting. Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 120; CoreDNS can
#        take a minute to reload a fixed ConfigMap on its own)
# Exit:  0 recovered | 1 not fixed | 2 connection/setup error
set -euo pipefail

SCENARIO="coredns-broken"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-node01}"
TIMEOUT="${VERIFY_TIMEOUT:-120}"
INTERVAL=5
NS="break-fix-app"
FQDN="web.${NS}.svc.cluster.local"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."

require_lab_context
# One lab operation at a time: no inject or reset can start while this looks at
# the cluster (reset.sh and selftest.sh already hold the lock).
lab_lock

owner="$(kubectl get namespace "$NS" -o jsonpath='{.metadata.labels.k8s-break-fix-lab/scenario}' 2>/dev/null || true)"
if [[ "$owner" != "$SCENARIO" ]]; then
  printf 'ERROR: the namespace %s of this scenario was not found. Run ./inject.sh first.\n' "$NS" >&2
  exit 2
fi
kubectl -n "$NS" get pod client >/dev/null 2>&1 || {
  printf 'ERROR: pod/client is missing from %s. Run ./reset.sh, then ./inject.sh.\n' "$NS" >&2
  exit 2
}

passes=0
need=2
deadline=$((SECONDS + TIMEOUT))
if ((ONCE == 1)); then
  need=1
  deadline=$SECONDS
fi
while true; do
  resolves=fail
  reach=fail
  kubectl -n "$NS" exec client -- nslookup "$FQDN" >/dev/null 2>&1 && resolves=ok
  client_gets_page "$NS" web && reach=ok

  # An API error is exit 2, never "0 replicas" (which would read as not fixed).
  if ! available="$(kubectl -n kube-system get deployment coredns -o jsonpath='{.status.availableReplicas}' 2>&1)"; then
    printf 'ERROR: cannot read the CoreDNS Deployment: %s\n' "$available" >&2
    exit 2
  fi
  available="${available:-0}"

  if [[ "$resolves" == ok && "$reach" == ok && "$available" -gt 0 ]]; then
    passes=$((passes + 1))
    if ((passes >= need)); then
      printf 'RECOVERED: %s resolves, client reaches http://web, CoreDNS has %s available replica(s).\n' "$FQDN" "$available"
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
  else
    passes=0
  fi

  # Out of time, but only if the last check FAILED: a passing check always
  # gets to finish the stability run (otherwise a fix that lands right at the
  # deadline would be reported as "not fixed" while everything works).
  if ((SECONDS >= deadline && passes == 0)); then
    # A failed exec can also mean the API or exec itself is broken: then it is
    # an error, not "not fixed".
    if ! kubectl -n "$NS" exec client -- true >/dev/null 2>&1; then
      printf 'ERROR: kubectl exec into client fails, so the checks prove nothing.\n' >&2
      exit 2
    fi
    printf 'NOT FIXED: client cannot resolve or reach web (resolve=%s, http=%s, CoreDNS available=%s).\n' \
      "$resolves" "$reach" "$available"
    exit 1
  fi
  sleep "$INTERVAL"
done
