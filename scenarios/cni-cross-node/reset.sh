#!/usr/bin/env bash
# Restores the healthy state for the cni-cross-node scenario.
# Safe to run repeatedly. It removes only the exact firewall rule that
# inject.sh added (recorded port + its unique comment), deletes the namespace only if
# this scenario created it (label check) and waits for that, then runs verify.sh.
# Exit code: that of verify.sh (0 healthy, 1 not healthy, 2 error).
# Usage: K8S_BREAK_FIX_LAB=1 ./reset.sh [node]   (default: the node this scenario broke last, else node01)
set -euo pipefail

NODE="${1:-}"
NS="break-fix-app"
SCENARIO="cni-cross-node"
TIMEOUT="${RESET_TIMEOUT:-120}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "${SCRIPT_DIR}/../../scripts/lib.sh"

require_lab_switch
require_lab_context
resolve_node "$SCENARIO" "$NODE"
require_worker_node "$NODE"

# The record is "<port> <mark>"; the mark is the rule's comment, unique to each
# injection, so an identical rule somebody else added is never touched. Whether
# the rule exists is read from the whole chain: a listing that fails, or does
# not look like a chain, means "could not look", and the record stays (without
# it the rule could never be found again).
# Remote exit codes: 0 rule removed | 10 nothing recorded | 11 recorded, but already gone
#                    13 the firewall or the record could not be read: record kept
#                    14 record of an older version of this lab: kept.
rc=0
lab_ssh "$NODE" 'sudo -n bash -s' <<'REMOTE' || rc=$?
set -euo pipefail
DIR=/var/lib/k8s-break-fix/cni-cross-node

rm -f "$DIR/record.tmp"
[[ ! -e "$DIR/port" ]] || exit 14
[[ -f "$DIR/record" ]] || exit 10
read -r port mark <"$DIR/record" || true
# Byte for byte: read drops NUL bytes, which could make a corrupt record valid.
printf '%s %s\n' "$port" "$mark" | cmp -s - "$DIR/record" || { echo "the record $DIR/record is malformed" >&2; exit 13; }
[[ "$port" =~ ^[0-9]+$ && "$mark" =~ ^node-hardening-[0-9A-Z-]+$ ]] || { echo "the record $DIR/record is malformed" >&2; exit 13; }

rules="$(iptables -w 5 -S INPUT)" || exit 13
grep -q '^-P INPUT ' <<<"$rules" || { echo "unexpected iptables output" >&2; exit 13; }
if ! grep -qE -- "--comment \"?${mark}\"?( |\$)" <<<"$rules"; then
  rm -f "$DIR/record"
  exit 11
fi
iptables -w 5 -D INPUT -p udp --dport "$port" -m comment --comment "$mark" -j DROP || exit 13
# The injection is undone: remove the record so a second reset is a no-op.
rm -f "$DIR/record"
REMOTE

case "$rc" in
  0) log "Firewall rule from the injection removed on ${NODE}." ;;
  10) log "Nothing to restore on ${NODE}: no injection recorded there." ;;
  11) log "The rule from the injection was already gone on ${NODE} (fixed by hand)." ;;
  14) die "The injection on ${NODE} was made by an older version of this lab (record /var/lib/k8s-break-fix/cni-cross-node/port). Undo it by hand: delete the rule with the comment node-hardening and that file." ;;
  13) die "Could not read the firewall or the injection record on ${NODE}; nothing changed there and the record is kept. Fix that and run reset again." ;;
  *) die "Could not reset ${NODE} (ssh or sudo error, exit ${rc})." ;;
esac

# Remove the workload, but only if THIS injection created the namespace.
read_scenario_namespace "$NS" "$SCENARIO"
if [[ "$NS_STATE" == ours ]]; then
  delete_scenario_namespace "$NS" "$NS_UID" "$TIMEOUT"
fi

# verify.sh reports the health, decides the exit code and marks the state as
# recovered on success.
log "Checking pod traffic between nodes:"
"${SCRIPT_DIR}/verify.sh" "$NODE"
