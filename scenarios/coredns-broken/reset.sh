#!/usr/bin/env bash
# Restores the healthy state for the coredns-broken scenario.
# Safe to run repeatedly. Run it ON the control plane.
#   - CoreDNS: restores the original Corefile ONLY if the live one is still
#     exactly the injected one (same checksum), then restarts CoreDNS. If it was
#     already fixed by hand back to the original, only the records are removed.
#     If it was changed in some other way, it is left untouched with a warning.
#   - Workload: if this scenario created the namespace, runs verify.sh, then
#     (only if it passed) deletes the namespace and waits for that.
# Exit code: that of verify.sh when the namespace existed; otherwise 0, or 1 if
# the Corefile was left in an unexpected state.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default node: node01)
set -euo pipefail

SCENARIO="coredns-broken"
NODE="${1:-node01}"
NS="break-fix-app"
TIMEOUT="${RESET_TIMEOUT:-120}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-coredns.sh
source "${SCRIPT_DIR}/lib-coredns.sh"

require_lab_switch
require_lab_context

DIR="${STATE_DIR}/${SCENARIO}"
ORIG="${DIR}/Corefile.orig"
SHA="${DIR}/injected.sha256"

LIVE="${DIR}/Corefile.live"

# Checksum of a Corefile ignoring trailing newlines: a manual fix (kubectl edit,
# vim) may add or drop the final newline, and that must still count as "back to
# the original". The check for "still exactly the injected change" stays byte
# for byte.
trimmed_sha() { printf '%s' "$(cat "$1")" | sha256sum | awk '{print $1}'; }

restart_coredns() {
  kubectl -n kube-system rollout restart deployment/coredns >/dev/null || die "Could not restart CoreDNS."
  kubectl -n kube-system rollout status deployment/coredns --timeout="${TIMEOUT}s" >/dev/null 2>&1 ||
    die "CoreDNS did not become ready after the restore."
}

# --- CoreDNS -----------------------------------------------------------------
unexpected=0
if [[ -f "$ORIG" && -f "$SHA" ]]; then
  read_corefile "$LIVE" || die "Cannot read the CoreDNS ConfigMap."
  if [[ "$(file_sha "$LIVE")" == "$(cat "$SHA")" ]]; then
    write_corefile "$ORIG" "$CF_RV" ||
      die "Could not restore the CoreDNS ConfigMap (did it change since it was read?)."
    restart_coredns
    rm -f "$ORIG" "${DIR}/Corefile.injected" "$SHA" "$LIVE"
    log "Original CoreDNS Corefile restored and CoreDNS restarted."
  elif [[ "$(trimmed_sha "$LIVE")" == "$(trimmed_sha "$ORIG")" ]]; then
    # A reset interrupted between the restore and the restart ends here too: the
    # old pods may still be crashing, so restart CoreDNS unless it is running.
    kubectl -n kube-system rollout status deployment/coredns --timeout=15s >/dev/null 2>&1 || restart_coredns
    rm -f "$ORIG" "${DIR}/Corefile.injected" "$SHA" "$LIVE"
    log "The CoreDNS Corefile is already back to the original (fixed by hand, or an interrupted run)."
  else
    unexpected=1
    rm -f "$LIVE"
    log "WARNING: the CoreDNS Corefile changed since the injection and is not the original; left untouched. Original saved in ${ORIG}."
  fi
else
  log "Nothing to restore in CoreDNS: no injection recorded."
fi

# --- Workload ----------------------------------------------------------------
# A failed lookup is an error, never "no namespace, all clean".
ns_info="$(kubectl get namespace "$NS" --ignore-not-found -o jsonpath='{.metadata.name} {.metadata.labels.k8s-break-fix-lab/scenario}')" ||
  die "Cannot read namespace ${NS} (is the API server reachable?); state not changed."
owner="${ns_info#* }"
[[ -n "$ns_info" ]] || owner=""
if [[ "$owner" != "$SCENARIO" ]]; then
  if [[ -n "$ns_info" ]]; then
    log "Namespace ${NS} exists but was not created by ${SCENARIO} (label: '${owner:-none}'); left untouched."
  fi
  if ((unexpected == 1)); then
    exit 1
  fi
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

# An interrupted inject can leave the namespace without its whole workload.
if delete_incomplete_workload "$NS" "$TIMEOUT"; then
  ((unexpected == 0)) || exit 1
  state_mark_recovered "$SCENARIO" "$NODE"
  exit 0
fi

log "Checking name resolution:"
rc=0
"${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?

# If verification failed, keep the namespace: the next reset must be able to
# check again, instead of finding nothing and calling it recovered.
if ((rc != 0)); then
  log "Verification failed; namespace ${NS} kept so the next reset can check again."
  exit "$rc"
fi

delete_scenario_namespace "$NS" "$TIMEOUT"

exit "$rc"
