#!/usr/bin/env bash
# Restores the healthy state for the kubelet-misconfig scenario.
# Safe to run repeatedly. It restores the original config.yaml ONLY if the
# current file is exactly the one inject.sh wrote (same checksum). If the file
# is the original (fixed by hand, or the injection was interrupted before it
# changed the file), only the records are removed. If it changed in any other
# way, it is left alone with a warning, and its records are removed only after
# the node proves healthy with that same file (so the lab can be injected again).
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error). It reports
# node health, NOT whether the file was restored: exit 0 after a checksum
# warning means the node is healthy with a file this script did not write.
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: the node this scenario broke last, else node01)
set -euo pipefail

SCENARIO="kubelet-misconfig"
NODE="${1:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context
resolve_node "$SCENARIO" "$NODE"
require_worker_node "$NODE"

# Remote exit codes: 0 restored | 10 nothing recorded | 11 file changed since injection
#                    12 config.yaml is the original, records removed (fixed by
#                       hand, or the injection stopped before changing it).
rc=0
seen="$(
  lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE'
set -euo pipefail
CONFIG=/var/lib/kubelet/config.yaml
NEW="${CONFIG}.k8s-break-fix-new"
DIR=/var/lib/k8s-break-fix/kubelet-misconfig
ORIG="$DIR/config.yaml.orig"
SHA="$DIR/injected.sha256"
AT="$DIR/swapped_at"

# Leftovers of an interrupted injection (never live files): safe to remove.
rm -f "$NEW" "$DIR/config.yaml.orig.tmp" "$DIR/injected.sha256.tmp" "$DIR/swapped_at.tmp"

# Records are removed in the order SHA, ORIG, AT, so an interrupted removal
# leaves ORIG+AT (handled below) or AT alone. AT alone is an orphan of this
# scenario's own records: remove it, or the next inject refuses (exit 5).
if [[ ! -f "$ORIG" && ! -f "$SHA" ]]; then
  rm -f "$AT"
  exit 10
fi

actual="$(sha256sum "$CONFIG" | awk '{print $1}')"
if [[ -f "$ORIG" && "$actual" == "$(sha256sum "$ORIG" | awk '{print $1}')" ]]; then
  # A reset interrupted right after putting the file back never restarted the
  # kubelet: do it now if it is not running.
  systemctl is-active --quiet kubelet || systemctl restart kubelet
  rm -f "$SHA" "$ORIG" "$AT"
  exit 12
fi
if [[ -f "$ORIG" && -f "$SHA" && "$actual" == "$(cat "$SHA")" ]]; then
  cp -a "$ORIG" "$NEW"
  # An edit made since the checksum above is kept, and so are the records.
  actual="$(sha256sum "$CONFIG" | awk '{print $1}')"
  [[ "$actual" == "$(cat "$SHA")" ]] || { rm -f "$NEW"; echo "$actual"; exit 11; }
  mv -fT "$NEW" "$CONFIG"
  systemctl restart kubelet
  # The injection is undone: remove its records so a second reset is a no-op.
  rm -f "$SHA" "$ORIG" "$AT"
  exit 0
fi
echo "$actual"
exit 11
REMOTE
)" || rc=$?

changed=0
case "$rc" in
  0) log "Original config.yaml restored on ${NODE} and kubelet restarted." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11)
    changed=1
    log "WARNING: config.yaml on ${NODE} changed since the injection; NOT restored, file left untouched."
    ;;
  12) log "config.yaml on ${NODE} is already the original (fixed by hand, or the injection stopped before changing it); records removed." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# The restore result above is separate from node health: verify.sh reports the
# health and decides the exit code (0 healthy, 1 not healthy, 2 error). The
# state is marked below, after the cleanup.
log "Checking node health on ${NODE}:"
rc=0
verify_without_marking "${SCRIPT_DIR}/verify.sh" "$NODE" || rc=$?
((rc == 0)) || exit "$rc"

# The checksum taken BEFORE the health check is tested again now: a file changed
# meanwhile was never proven to work, so its records must stay.
if ((changed == 1)); then
  [[ "$seen" =~ ^[0-9a-f]{64}$ ]] || die "Could not read the checksum of the changed config.yaml on ${NODE}; injection records kept."
  rc=0
  lab_ssh "$NODE" 'sudo -n bash -s' <<REMOTE || rc=$?
set -euo pipefail
DIR=/var/lib/k8s-break-fix/kubelet-misconfig
[[ "\$(sha256sum /var/lib/kubelet/config.yaml | awk '{print \$1}')" == "${seen}" ]] || exit 7
rm -f "\$DIR/injected.sha256"
rm -f "\$DIR/config.yaml.orig"
rm -f "\$DIR/swapped_at"
REMOTE
  if ((rc == 7)); then
    log "WARNING: config.yaml on ${NODE} changed again during the check; everything is kept so the next reset can check again."
    exit 1
  fi
  ((rc == 0)) || die "Could not remove the injection records on ${NODE} (exit ${rc})."
  log "The changed config.yaml works: kept as it is, injection records removed."
fi
state_mark_recovered "$SCENARIO" "$NODE"
