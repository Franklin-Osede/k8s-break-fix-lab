#!/usr/bin/env bash
# Shared safety checks and state handling for k8s-break-fix-lab.
# This file is meant to be sourced by the other scripts, not executed.

# Repository root (one level above scripts/).
LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export LAB_ROOT

# The only kubeconfig context the lab will ever act on.
LAB_CONTEXT="${LAB_CONTEXT:-kubernetes-admin@kubernetes}"

# Local state file: one injection at a time.
STATE_DIR="${HOME}/.k8s-break-fix"
STATE_FILE="${STATE_DIR}/state"

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------

log() { printf '[lab] %s\n' "$*" >&2; }

# Errors and refusals exit with 2 so they are never confused with
# "not fixed yet" (exit 1) from a verify.sh script.
die() {
  printf '[lab] ERROR: %s\n' "$*" >&2
  exit 2
}

# ---------------------------------------------------------------------------
# Safety checks
# ---------------------------------------------------------------------------

# Explicit opt-in switch, so nothing breaks by accident. Every script that
# changes the cluster calls it, so it also takes the lab lock.
require_lab_switch() {
  [[ "${K8S_BREAK_FIX_LAB:-}" == "1" ]] ||
    die "Refusing to run: set K8S_BREAK_FIX_LAB=1 to confirm this is a disposable training cluster."
  lab_lock
}

# One lab operation at a time (inject, reset, selftest), enforced with flock.
# The state file alone cannot stop two processes that check it at the same
# moment. The first caller takes the lock on fd 9 and exports
# K8S_BREAK_FIX_LOCK_HELD=1, so the scripts it starts (for example random.sh
# starting inject.sh, or selftest.sh starting everything) do not lock again.
# The lock is released when that first process exits.
lab_lock() {
  [[ "${K8S_BREAK_FIX_LOCK_HELD:-}" == "1" ]] && return 0
  command -v flock >/dev/null 2>&1 || die "flock not found (package util-linux)."
  mkdir -p "$STATE_DIR"
  chmod 700 "$STATE_DIR"
  exec 9>"${STATE_DIR}/lock"
  flock -n 9 || die "Another lab operation is running (lock: ${STATE_DIR}/lock). Wait for it to finish."
  export K8S_BREAK_FIX_LOCK_HELD=1
}

# Never touch any cluster other than the configured lab context.
require_lab_context() {
  local current
  current="$(kubectl config current-context 2>/dev/null)" ||
    die "Could not read the current kubeconfig context."
  [[ "$current" == "$LAB_CONTEXT" ]] ||
    die "Refusing to run: current context is '${current}', expected '${LAB_CONTEXT}' (override with LAB_CONTEXT)."
  require_registered_cluster
}

# The context name alone is weak: every kubeadm cluster calls its admin context
# kubernetes-admin@kubernetes. The UID of the kube-system namespace is unique
# per cluster. The first run registers it (trust on first use) in
# ~/.k8s-break-fix/cluster-uid; after that, any other cluster is refused.
# While the UID check passes, the fingerprint of the cluster CA in the
# kubeconfig is recorded too (cluster-ca-sha256). When the API server does not
# answer (Lab 4 breaks it), that fingerprint, read offline from the
# kubeconfig, is the identity check instead: reset and verify must still work,
# and still refuse another cluster. Without a recorded fingerprint they refuse.
cluster_ca_fingerprint() {
  local data
  data="$(kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' 2>/dev/null)" ||
    return 1
  [[ -n "$data" ]] || return 1
  printf '%s' "$data" | sha256sum | awk '{print $1}'
}

require_registered_cluster() {
  local uid registered ca file="${STATE_DIR}/cluster-uid" cafile="${STATE_DIR}/cluster-ca-sha256"
  if ! uid="$(kubectl get namespace kube-system -o jsonpath='{.metadata.uid}' 2>/dev/null)"; then
    [[ -f "$cafile" ]] ||
      die "Could not read the cluster identity (kube-system namespace UID; is the API server reachable?), and no cluster CA fingerprint is recorded yet to check offline."
    ca="$(cluster_ca_fingerprint)" ||
      die "The API server is not answering and the cluster CA could not be read from the kubeconfig; refusing to run."
    [[ "$ca" == "$(cat "$cafile")" ]] ||
      die "Refusing to run: the API server is not answering and the kubeconfig's cluster CA is not the registered lab cluster's (${cafile})."
    return 0
  fi
  [[ -n "$uid" ]] || die "The kube-system namespace has no UID; refusing to run."
  if [[ -f "$file" ]]; then
    registered="$(cat "$file")"
    [[ "$uid" == "$registered" ]] ||
      die "Refusing to run: this cluster (kube-system UID ${uid}) is not the registered lab cluster (${registered}). If you rebuilt the lab cluster on purpose, delete ${file}."
  else
    mkdir -p "$STATE_DIR"
    chmod 700 "$STATE_DIR"
    printf '%s\n' "$uid" >"$file"
    log "Registered this cluster as the lab cluster (kube-system UID ${uid})."
  fi
  # While the UID proves this is the lab cluster, keep the recorded CA
  # fingerprint current (also after a rebuilt cluster was registered anew).
  if ca="$(cluster_ca_fingerprint)" && [[ "$ca" != "$(cat "$cafile" 2>/dev/null)" ]]; then
    printf '%s\n' "$ca" >"$cafile"
    log "Recorded the lab cluster's CA fingerprint (${cafile})."
  fi
}

# For scenarios that take the API server down (Lab 4): reset and verify will
# have to identify the cluster offline, so refuse to start unless a CA
# fingerprint is recorded AND matches the current kubeconfig. Call it after
# require_lab_context (which records it while the API answers).
require_offline_identity() {
  local ca cafile="${STATE_DIR}/cluster-ca-sha256"
  ca="$(cluster_ca_fingerprint)" ||
    die "Cannot read the cluster CA from the kubeconfig; reset could not identify the cluster while the API server is down. Refusing to inject."
  [[ -s "$cafile" && "$ca" == "$(cat "$cafile")" ]] ||
    die "No verified CA fingerprint recorded for this cluster (${cafile}); reset could not identify it while the API server is down. Refusing to inject."
}

# Node scenarios must target workers only. A node counts as control plane if it
# carries a control-plane/master role label or runs a kube-apiserver pod.
require_worker_node() {
  local node="$1"
  kubectl get node "$node" >/dev/null 2>&1 ||
    die "Node '${node}' not found (or the API server is unreachable)."

  local label hits
  for label in node-role.kubernetes.io/control-plane node-role.kubernetes.io/master; do
    hits="$(kubectl get nodes -l "$label" -o name)" || die "Could not list nodes."
    if grep -qxF "node/${node}" <<<"$hits"; then
      die "Refusing to target '${node}': it is a control-plane node."
    fi
  done

  hits="$(kubectl get pods -n kube-system -l component=kube-apiserver \
    --field-selector "spec.nodeName=${node}" -o name)" || die "Could not list kube-system pods."
  [[ -z "$hits" ]] ||
    die "Refusing to target '${node}': it runs kube-apiserver."
}

# Control-plane scenarios must target the single control-plane node of the lab.
# Needs a working API server, so call it only before breaking anything.
require_control_plane_node() {
  local node="$1" hits count
  hits="$(kubectl get nodes -l node-role.kubernetes.io/control-plane -o name)" ||
    die "Could not list nodes (is the API server reachable?)."
  count="$(grep -c . <<<"$hits" || true)"
  [[ "$count" == "1" ]] ||
    die "Expected exactly one control-plane node, found ${count}; this scenario is for a single control-plane lab."
  grep -qxF "node/${node}" <<<"$hits" ||
    die "Refusing to target '${node}': it is not the control-plane node."
}

# --- The shared namespace of the client/web scenarios -------------------------
# Ownership needs more than a name and a label. Each injection creates the
# namespace with a unique mark (an annotation) in one exclusive operation:
# `kubectl create` fails if it already exists, so one is never adopted. Mark AND
# UID are then recorded together, and every reset needs both to match. A
# namespace that took the name has another UID, even with everything else copied.
#   NS_RECORD_FILE   "<mark> <uid>" of the namespace this lab created last. A new
#                    attempt never touches it until its own creation succeeded.
#   NS_PENDING_FILE  "<mark>" of a creation whose result is not known yet
#                    (interrupted, or the API's answer was lost), or
#                    "<mark> <uid>" once it is known. One rename then turns it
#                    into the record, so there is no step that can fail halfway.
# A recorded UID always wins: nothing read from the cluster later replaces it.
NS_RECORD_FILE="${STATE_DIR}/namespace-record"
NS_PENDING_FILE="${STATE_DIR}/namespace-pending"

# A unique id for something this lab creates. Letters, digits and "-" only.
new_mark() { printf '%s-%s-%s' "$(date -u +%Y%m%dT%H%M%SZ)" "$$" "$RANDOM"; }

# Writes file <file> with one line, whole or not at all.
write_record() { # <file> <line>
  mkdir -p "$STATE_DIR" && printf '%s\n' "$2" >"$1.tmp" && mv -f "$1.tmp" "$1"
}

# Refuses if the namespace exists, and also if that cannot be read: "could not
# look" is never "not there".
require_namespace_absent() { # <ns>
  local o
  o="$(kubectl get namespace "$1" --ignore-not-found -o name)" ||
    die "Cannot check whether namespace $1 exists (is the API server reachable?); nothing changed."
  [[ -z "$o" ]] ||
    die "Namespace $1 already exists (from an earlier run). Run 'scripts/random.sh reset' or that scenario's reset.sh first."
}

# Settles a creation whose result is not known: if the namespace carries the
# pending mark, it is ours and is recorded with its UID; otherwise the creation
# never happened. Returns 1 if that cannot be done now (still pending).
settle_pending_namespace() { # <ns>
  local mark uid recorded="" info
  [[ -f "$NS_PENDING_FILE" ]] || return 0
  read -r mark uid <"$NS_PENDING_FILE" || true
  [[ ! -f "$NS_RECORD_FILE" ]] || read -r recorded _ <"$NS_RECORD_FILE" || true
  if [[ -n "$mark" && "$mark" == "$recorded" ]]; then
    # Already recorded with its UID, which wins. The leftover is harmless.
    rm -f "$NS_PENDING_FILE" || true
    return 0
  fi
  if [[ -z "$uid" ]]; then
    info="$(kubectl get namespace "$1" --ignore-not-found \
      -o jsonpath='{.metadata.annotations.k8s-break-fix-lab/injection} {.metadata.uid}')" || return 1
    if [[ -z "$mark" || "$info" != "$mark "?* ]]; then
      rm -f "$NS_PENDING_FILE"
      return
    fi
    write_record "$NS_PENDING_FILE" "$info" || return 1
  fi
  mv -f "$NS_PENDING_FILE" "$NS_RECORD_FILE"
}

# Forgets the namespace once it is gone. The pending file goes first: if it
# cannot be removed the record stays, so its UID keeps winning.
forget_namespace() {
  rm -f "$NS_PENDING_FILE" && rm -f "$NS_RECORD_FILE"
}

create_owned_namespace() {
  local ns="$1" scenario="$2" mark uid
  settle_pending_namespace "$ns" || return 1
  mark="$(new_mark)"
  write_record "$NS_PENDING_FILE" "$mark" || return 1
  uid="$(
    kubectl create -f - -o jsonpath='{.metadata.uid}' <<YAML
apiVersion: v1
kind: Namespace
metadata:
  name: ${ns}
  labels:
    app.kubernetes.io/part-of: k8s-break-fix-lab
    k8s-break-fix-lab/scenario: ${scenario}
  annotations:
    k8s-break-fix-lab/injection: "${mark}"
YAML
  )" || {
    # Refused, or created and the answer lost? Look; if that fails too, the
    # attempt stays pending and the next reset settles it.
    settle_pending_namespace "$ns" || true
    return 1
  }
  [[ "$uid" =~ ^[A-Za-z0-9-]+$ ]] || return 1
  write_record "$NS_PENDING_FILE" "$mark $uid" && mv -f "$NS_PENDING_FILE" "$NS_RECORD_FILE"
}

# Prints the first Ready worker node other than the given one (empty if none).
# Used by scenarios that need pods on two different nodes.
other_worker_node() {
  local skip="$1"
  kubectl get nodes \
    -l '!node-role.kubernetes.io/control-plane,!node-role.kubernetes.io/master' \
    -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' |
    awk -v skip="$skip" '$1 != skip && $2 == "True" { print $1; exit }'
}

# Returns 0 if EVERY CoreDNS pod resolves <service>.<ns>.svc.cluster.local to
# <cluster-ip>, asked one by one from the pod "client" in <ns>. Seen on the real
# cluster (runs kube-proxy-broken-20261227T094129Z and
# readiness-probe-failing-20261227T115938Z): shortly after a Service is
# created, its short name can still resolve to 127.0.0.1 (the upstream answer
# for the bare name), even after it worked once. Hypothesis (UNVERIFIED): one
# CoreDNS replica still caches NXDOMAIN while the other already knows the name.
# A failed read, no CoreDNS pod, or a pod without an IP yet is never
# "resolves". Only finished pods (Succeeded/Failed, e.g. evicted) are skipped:
# they answer nobody.
service_resolves_everywhere() { # <ns> <service> <cluster-ip>
  local pods name phase ip o asked=0
  pods="$(kubectl -n kube-system get pods -l k8s-app=kube-dns \
    -o jsonpath='{range .items[*]}{.metadata.name}|{.status.phase}|{.status.podIP}{"\n"}{end}' 2>/dev/null)" || return 1
  while IFS='|' read -r name phase ip; do
    [[ -n "$name" ]] || continue
    [[ "$phase" == Succeeded || "$phase" == Failed ]] && continue
    [[ -n "$ip" ]] || return 1
    # busybox nslookup may exit non-zero although it printed the address.
    o="$(kubectl -n "$1" exec client -- nslookup "$2.$1.svc.cluster.local" "$ip" 2>/dev/null </dev/null || true)"
    grep -qE "^Address:[[:space:]]+${3//./\\.}\$" <<<"$o" || return 1
    asked=$((asked + 1))
  done <<<"$pods"
  ((asked > 0))
}

# Returns 0 if the pod "client" in <ns> gets the whole nginx page from <host>:
# kubectl exec (so wget) exits 0 AND the page is the nginx one. A partial page
# followed by a wget error is a failure.
client_gets_page() { # <ns> <host>
  local page
  page="$(kubectl -n "$1" exec client -- wget -qO- -T 3 "http://$2/" 2>/dev/null)" || return 1
  grep -q 'Welcome to nginx' <<<"$page"
}

# Returns 0 only on positive evidence: wget ran in the pod "client", failed, and
# printed exactly <line>. A kubectl exec or API error is never evidence of a
# break, and neither is another wget error (e.g. a refusal by 127.0.0.1).
client_error_is() { # <ns> <host> <line>
  local o rc=0
  o="$(kubectl -n "$1" exec client -- wget -qO- -T 3 "http://$2/" 2>&1)" || rc=$?
  ((rc != 0)) && grep -qxF -- "$3" <<<"$o"
}

# ONE read of namespace <ns>. Sets NS_STATE to "absent", "ours" (it has this
# scenario's label, and its mark AND its UID are the recorded ones) or "foreign"
# (another label; logged), and NS_UID. A failed lookup is an error, never
# "absent". This scenario's label without the recorded mark and UID is an error
# too: ownership cannot be proven, so nothing is touched.
read_scenario_namespace() { # <ns> <scenario>
  local info label mark
  NS_STATE=absent NS_UID=""
  settle_pending_namespace "$1" ||
    die "Cannot read namespace $1 (is the API server reachable?); state not changed."
  info="$(kubectl get namespace "$1" --ignore-not-found \
    -o jsonpath='{.metadata.uid}|{.metadata.labels.k8s-break-fix-lab/scenario}|{.metadata.annotations.k8s-break-fix-lab/injection}')" ||
    die "Cannot read namespace $1 (is the API server reachable?); state not changed."
  if [[ -z "$info" ]]; then
    forget_namespace || die "Cannot remove the records of namespace $1 in ${STATE_DIR}."
    return 0
  fi
  IFS='|' read -r NS_UID label mark <<<"$info"
  [[ -n "$NS_UID" ]] || die "Namespace $1 was read without a UID; state not changed."
  if [[ "$label" != "$2" ]]; then
    NS_STATE=foreign
    log "Namespace $1 exists but was not created by $2 (label: '${label:-none}'); left untouched."
    return 0
  fi
  [[ -n "$mark" && "$mark $NS_UID" == "$(cat "$NS_RECORD_FILE" 2>/dev/null)" ]] ||
    die "Namespace $1 has the label of $2 but is not the one this lab recorded (mark and UID in ${NS_RECORD_FILE}); left untouched. If it is not somebody else's, delete it yourself: kubectl delete namespace $1"
  # shellcheck disable=SC2034  # used by the reset.sh scripts
  NS_STATE=ours
}

# Deletes the namespace <ns> whose UID is <uid> and waits until it is gone. The
# UID is a precondition checked by the API server: a namespace with the same
# name but another UID is never deleted.
delete_scenario_namespace() { # <ns> <uid> <timeout in seconds>
  local now deadline ok=1
  [[ "$2" =~ ^[A-Za-z0-9-]+$ ]] || die "No valid UID for namespace $1; nothing deleted."
  kubectl delete --raw "/api/v1/namespaces/$1" -f - >/dev/null <<JSON || ok=0
{"kind":"DeleteOptions","apiVersion":"v1","preconditions":{"uid":"$2"}}
JSON
  if ((ok == 0)); then
    # Fine only if it is already gone, or ours and already being deleted.
    now="$(kubectl get namespace "$1" --ignore-not-found -o jsonpath='{.metadata.uid}|{.metadata.deletionTimestamp}')" &&
      [[ -z "$now" || "$now" == "$2|"?* ]] ||
      die "Could not delete namespace $1 (uid $2); did somebody replace it? Nothing deleted."
  fi
  deadline=$((SECONDS + $3))
  until now="$(kubectl get namespace "$1" --ignore-not-found -o jsonpath='{.metadata.uid}' 2>/dev/null)" && [[ "$now" != "$2" ]]; do
    ((SECONDS < deadline)) || die "Namespace $1 was not deleted within $3s."
    sleep 1
  done
  forget_namespace || die "Namespace $1 deleted, but its records in ${STATE_DIR} cannot be removed."
  log "Namespace $1 deleted."
}

# An interrupted inject can leave the scenario's namespace without all of its
# workload. Then there is nothing to restore or verify, and the namespace would
# block every later inject. Returns 0 after deleting such a namespace, 1 if the
# workload is complete. A failed lookup is an error, never "missing".
# Call it only when read_scenario_namespace said "ours".
delete_incomplete_workload() { # <ns> <uid> <timeout in seconds>
  local workload
  workload="$(kubectl -n "$1" get deployment/web service/web pod/client --ignore-not-found -o name)" ||
    die "Cannot read the workload in $1 (is the API server reachable?); state not changed."
  (($(grep -c . <<<"$workload") < 3)) || return 1
  log "The workload in $1 is incomplete (interrupted injection); deleting the namespace this scenario created."
  delete_scenario_namespace "$1" "$2" "$3"
}

# --- Test pods of verify.sh (Labs 3 and 5) -------------------------------------
# Each run labels its pods with a unique id. The id is recorded BEFORE the pods
# are created and forgotten only once their deletion succeeded, so pods left by
# a failed cleanup or an interrupted verify are deleted by the next one.
PROBE_FILE="${STATE_DIR}/verify-pods"

record_probe() { # <id>
  mkdir -p "$STATE_DIR" && printf '%s\n' "$1" >>"$PROBE_FILE"
}

# Deletes the pods of every recorded id (and only those). Returns 1 if any
# deletion failed; its id stays recorded.
delete_recorded_probes() {
  local id left=""
  [[ -f "$PROBE_FILE" ]] || return 0
  while IFS= read -r id; do
    [[ "$id" =~ ^[0-9]+-[0-9]+-[0-9]+$ ]] || continue
    kubectl delete pod -n default -l "k8s-break-fix-lab/probe=${id}" --ignore-not-found --wait=false >/dev/null 2>&1 </dev/null ||
      left+="${id}"$'\n'
  done <"$PROBE_FILE"
  if [[ -n "$left" ]]; then
    printf '%s' "$left" >"${PROBE_FILE}.tmp" && mv -f "${PROBE_FILE}.tmp" "$PROBE_FILE"
    return 1
  fi
  rm -f "$PROBE_FILE"
}

# Prints the node's Ready condition status: True, False or Unknown.
node_ready_status() {
  kubectl get node "$1" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'
}

# Only inject into a healthy node, so the scenario starts from a known state.
require_node_ready() {
  local node="$1" status
  status="$(node_ready_status "$node")" || die "Could not read the status of node '${node}'."
  [[ "$status" == "True" ]] ||
    die "Node '${node}' is not Ready (status: ${status:-unknown}); refusing to inject."
}

# Run a command on a node over ssh. BatchMode and `sudo -n` in callers make it
# fail fast instead of hanging on a password prompt.
lab_ssh() {
  local node="$1"
  shift
  ssh -o BatchMode=yes -o ConnectTimeout=10 "$node" "$@"
}

# Run a command on a node: directly when the node is this machine (the scripts
# run on the control plane, which has no ssh to itself), over ssh otherwise.
# Stdin is passed through in both cases, so `... 'sudo -n bash -s' <<EOF` works.
lab_on_node() {
  local node="$1"
  shift
  if [[ "$node" == "$(hostname)" || "$node" == "$(hostname -s)" ]]; then
    bash -c "$*"
  else
    lab_ssh "$node" "$@"
  fi
}

# ---------------------------------------------------------------------------
# State handling
# ---------------------------------------------------------------------------
# Format (plain key=value lines, never sourced):
#   scenario=<name>
#   node=<node>
#   timestamp=<UTC ISO 8601 of the last change>
#   status=injecting|active|failed|recovered

# Write the state file atomically with mode 600.
state_write() {
  local scenario="$1" node="$2" status="$3" tmp
  mkdir -p "$STATE_DIR"
  chmod 700 "$STATE_DIR"
  tmp="$(umask 077 && mktemp "${STATE_DIR}/state.XXXXXX")"
  printf 'scenario=%s\nnode=%s\ntimestamp=%s\nstatus=%s\n' \
    "$scenario" "$node" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$status" >"$tmp"
  chmod 600 "$tmp"
  mv -f "$tmp" "$STATE_FILE"
}

# Print one value from the state file (empty if missing).
state_get() {
  [[ -f "$STATE_FILE" ]] || return 0
  sed -n "s/^${1}=//p" "$STATE_FILE" | head -n 1
}

# Refuse a new injection while a previous one is not recovered. "failed" and
# "injecting" count as active: the cluster may be half-broken.
require_no_active_injection() {
  local status
  status="$(state_get status)"
  case "$status" in
    "" | recovered) ;;
    *) die "A previous injection is still recorded as '${status}'. Fix it and run 'scripts/random.sh check', or run 'scripts/random.sh reset' (see 'scripts/random.sh reveal')." ;;
  esac
}

# Returns 0 if this scenario's injection on this node is recorded and not yet
# recovered, i.e. there is something of ours to undo.
state_is_pending() { # <scenario> <node>
  [[ "$(state_get scenario)" == "$1" && "$(state_get node)" == "$2" ]] || return 1
  case "$(state_get status)" in injecting | active | failed) return 0 ;; *) return 1 ;; esac
}

# Mark the recorded injection as recovered, but only if it matches. The caller
# must hold the lab lock since BEFORE it looked at the cluster (every verify.sh
# takes it): otherwise a slow verify of an old injection could mark a new one
# of the same scenario as recovered.
# While a reset runs verify.sh with verify_without_marking, this does nothing:
# the reset marks the state itself, once its cleanup has finished too.
state_mark_recovered() {
  local scenario="$1" node="$2"
  [[ "${K8S_BREAK_FIX_DEFER_RECOVERED:-}" != 1 ]] || return 0
  if [[ "$(state_get scenario)" == "$scenario" && "$(state_get node)" == "$node" ]]; then
    state_write "$scenario" "$node" recovered
  fi
}

# Runs a verify.sh for a reset that still has something to clean up afterwards.
verify_without_marking() { # <verify.sh> [args...]
  K8S_BREAK_FIX_DEFER_RECOVERED=1 "$@"
}
