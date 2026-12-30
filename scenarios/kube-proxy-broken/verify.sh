#!/usr/bin/env bash
# Checks whether the kube-proxy-broken scenario has been fixed.
# Three conditions, all required, twice in a row:
#   1. from client (on [node]), http://web AND the ClusterIP of Service web
#      return the nginx page (wget must also exit 0: a partial page is not ok),
#   2. kube-proxy runs and is Ready on [node],
#   3. the kube-proxy DaemonSet schedules a pod on every node and all of them
#      are updated and ready, so the fix also holds for future Services and
#      every node.
# Usage: ./verify.sh [--once] [node]   (default: the node this scenario broke last, else node01)
#   --once  observe once and answer now, no waiting. Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 120)
# Exit:  0 recovered | 1 not fixed | 2 connection/setup error
set -euo pipefail

SCENARIO="kube-proxy-broken"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-}"
TIMEOUT="${VERIFY_TIMEOUT:-120}"
INTERVAL=5
NS="break-fix-app"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-kube-proxy.sh
source "${DIR}/lib-kube-proxy.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."

require_lab_context
# One lab operation at a time: no inject or reset can start while this looks at
# the cluster (reset.sh and selftest.sh already hold the lock).
lab_lock
resolve_node "$SCENARIO" "$NODE"

require_scenario_namespace "$NS" "$SCENARIO"

cluster_ip="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.clusterIP}' 2>/dev/null)" && [[ -n "$cluster_ip" ]] || {
  printf 'ERROR: cannot read the ClusterIP of Service web in %s.\n' "$NS" >&2
  exit 2
}

# The whole request must work: kubectl exec (so wget) exits 0 AND the page is
# the nginx one. A partial page followed by a wget error is a failure.
page_ok() { # <host>
  local page
  page="$(kubectl -n "$NS" exec client -- wget -qO- -T 3 "http://$1/" 2>/dev/null)" || return 1
  grep -q 'Welcome to nginx' <<<"$page"
}

passes=0
need=2
deadline=$((SECONDS + TIMEOUT))
if ((ONCE == 1)); then
  need=1
  deadline=$SECONDS
fi
while true; do
  reach="cannot reach http://web"
  if page_ok web; then
    reach="reaches http://web but not its ClusterIP ${cluster_ip}"
    page_ok "$cluster_ip" && reach=ok
  fi

  # An API error is exit 2, never "no kube-proxy" (which would read as not fixed).
  if ! here="$(kube_proxy_ready_on "$NODE" 2>&1)" ||
    ! ds="$(kubectl -n kube-system get daemonset kube-proxy \
      -o jsonpath='{.status.desiredNumberScheduled}/{.status.numberReady}/{.status.updatedNumberScheduled}' 2>&1)" ||
    ! nodes="$(kubectl get nodes -o name 2>&1)"; then
    printf 'ERROR: cannot read kube-proxy or the nodes.\n' >&2
    exit 2
  fi
  IFS=/ read -r desired ds_ready updated <<<"$ds"
  total="$(grep -c . <<<"$nodes" || true)"
  everywhere=no
  [[ -n "$desired" && "$desired" == "$total" && "${ds_ready:-0}" == "$total" && "${updated:-0}" == "$total" ]] && everywhere=yes

  if [[ "$reach" == ok && "$here" == True && "$everywhere" == yes ]]; then
    passes=$((passes + 1))
    if ((passes >= need)); then
      # Still the same namespace after all that waiting?
      require_scenario_namespace "$NS" "$SCENARIO"
      printf 'RECOVERED: client reaches http://web and its ClusterIP, and kube-proxy is ready on %s and on all %s nodes.\n' "$NODE" "$total"
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
  else
    passes=0
  fi

  # Out of time, but only if the last check FAILED: a passing check always
  # gets to finish the stability run.
  if ((SECONDS >= deadline && passes == 0)); then
    [[ "$reach" == ok ]] || require_client_exec "$NS"
    # Symptoms only: which component is wrong is the learner's question.
    if [[ "$reach" == ok ]]; then
      printf 'NOT FIXED: client reaches http://web now, but the fix does not hold on every node or for Services created later.\n'
    else
      printf 'NOT FIXED: client %s.\n' "$reach"
    fi
    exit 1
  fi
  sleep "$INTERVAL"
done
