#!/usr/bin/env bash
# Restores the healthy state for the kube-scheduler-misconfig scenario.
# Safe to run repeatedly. It restores the original manifest ONLY if the current
# file is exactly the one inject.sh wrote (same checksum); a manifest changed
# since (for example, fixed by hand) is left alone. Then it checks that the
# scheduler works and, only if it does, deletes the namespace it created.
# Exit code: 0 healthy, 1 not healthy, 2 error.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: this machine's hostname)
set -euo pipefail

SCENARIO="kube-scheduler-misconfig"
NODE="${1:-$(hostname)}"
NS="break-fix-app"
TIMEOUT="${RESET_TIMEOUT:-120}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"
# shellcheck source=SCRIPTDIR/lib-scheduler.sh
source "${SCRIPT_DIR}/lib-scheduler.sh"

require_lab_switch
require_lab_context
trap 'delete_recorded_probes || true' EXIT

# 1. The manifest first: a problem with the namespace must not keep the cluster
# without a scheduler. Same steps as Lab 4; every partial state an interrupted
# inject or reset can leave is handled. Records are removed SHA first, so an
# interrupted removal leaves only the original copy ("already the original").
# Remote exit codes: 0 restored | 10 nothing recorded | 11 file changed since
# injection | 12 already the original (records removed).
rc=0
lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
MANIFEST=/etc/kubernetes/manifests/kube-scheduler.yaml
DIR=/var/lib/k8s-break-fix/kube-scheduler-misconfig
ORIG="$DIR/kube-scheduler.yaml.orig"
SHA="$DIR/injected.sha256"
STAGE="$DIR/kube-scheduler.yaml.restore"
rm -f "$DIR/kube-scheduler.yaml.k8s-break-fix-new" "$ORIG.tmp" "$SHA.tmp" "$STAGE"
[[ -f "$ORIG" || -f "$SHA" ]] || exit 10
actual="$(sha256sum "$MANIFEST" | awk '{print $1}')"
if [[ -f "$ORIG" && "$actual" == "$(sha256sum "$ORIG" | awk '{print $1}')" ]]; then
  rm -f "$SHA"
  rm -f "$ORIG"
  exit 12
fi
[[ -f "$ORIG" && -f "$SHA" && "$actual" == "$(cat "$SHA")" ]] || exit 11
cp -a "$ORIG" "$STAGE"
mv -fT "$STAGE" "$MANIFEST"
rm -f "$SHA"
rm -f "$ORIG"
REMOTE

changed=0
case "$rc" in
  0) log "Original kube-scheduler manifest restored on ${NODE}; the kubelet will recreate the pod." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11)
    changed=1
    log "WARNING: the manifest on ${NODE} changed since the injection; NOT restored, file left untouched."
    ;;
  12) log "The manifest on ${NODE} is already the original; injection records removed." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# 2. The check. With the workload in place verify.sh decides; without it (a
# second reset, or an interrupted inject) only the scheduler is checked.
read_scenario_namespace "$NS" "$SCENARIO"
workload=""
if [[ "$NS_STATE" == ours ]]; then
  workload="$(kubectl -n "$NS" get deployment web --ignore-not-found -o name)" ||
    die "Cannot read the workload in ${NS} (is the API server reachable?); state not changed."
fi
log "Checking the scheduler:"
rc=0
if [[ -n "$workload" ]]; then
  verify_without_marking "${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?
else
  wait_for_scheduler "${VERIFY_TIMEOUT:-120}" "${VERIFY_STABLE:-10}" || rc=$?
fi
if ((rc != 0)); then
  log "The scheduler is not confirmed healthy (exit ${rc}); everything else is kept so the next reset can check again."
  exit "$rc"
fi

# 3. The cleanup. A manifest fixed by hand works, so the saved original is no
# longer needed; left behind, it would block every later inject.
if ((changed == 1)); then
  lab_on_node "$NODE" 'sudo -n bash -s' <<'REMOTE' || die "Could not remove the injection records on ${NODE}."
set -euo pipefail
DIR=/var/lib/k8s-break-fix/kube-scheduler-misconfig
rm -f "$DIR/injected.sha256"
rm -f "$DIR/kube-scheduler.yaml.orig"
REMOTE
  log "The changed manifest works: kept as it is, injection records removed."
fi
if [[ "$NS_STATE" == ours ]]; then
  delete_scenario_namespace "$NS" "$NS_UID" "$TIMEOUT"
fi
state_mark_recovered "$SCENARIO" "$NODE"
exit 0
