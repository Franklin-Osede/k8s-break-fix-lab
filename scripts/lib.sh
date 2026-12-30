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
# Local records
# ---------------------------------------------------------------------------
# What this lab created is remembered in small files under STATE_DIR. They decide
# what a reset may delete, so they are only written and read with these two.

# Writes <file> with one <line>, whole or not at all, and reads it back. Fails if
# <file> is a directory (mv alone would move the new file into it).
write_record() { # <file> <line>
  mkdir -p "$STATE_DIR" && printf '%s\n' "$2" >"$1.tmp" && mv -fT "$1.tmp" "$1" &&
    [[ "$(read_record "$1")" == "$2" ]]
}

# Prints <file>, but only if Bash can represent it exactly: $(...) silently drops
# NUL bytes, which could turn a corrupt record into a valid one. Fails if the
# file is missing, unreadable, empty, has NUL bytes or lacks the final newline.
read_record() { # <file>
  local content
  [[ -f "$1" ]] || return 1
  content="$(cat "$1" 2>/dev/null | tr '\000' '?')" || return 1
  [[ -n "$content" ]] && printf '%s\n' "$content" | cmp -s - "$1" || return 1
  printf '%s\n' "$content"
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

# Works on a private copy of the current context from here on. Without it, a
# "kubectl config use-context" in another terminal would send the rest of a
# running script to another cluster, after the identity check. The scripts this
# one starts inherit the copy. It is named after this process; copies of
# processes that ended are removed here.
pin_kubeconfig() {
  local copy pid
  [[ "${K8S_BREAK_FIX_KUBECONFIG_PINNED:-}" != 1 ]] || return 0
  mkdir -p "$STATE_DIR"
  chmod 700 "$STATE_DIR"
  for copy in "$STATE_DIR"/kubeconfig.*; do
    pid="${copy##*.}"
    if [[ "$pid" =~ ^[0-9]+$ ]] && ! kill -0 "$pid" 2>/dev/null; then rm -f "$copy"; fi
  done
  copy="${STATE_DIR}/kubeconfig.$$"
  rm -f "$copy"
  (umask 077 && kubectl config view --raw --minify --flatten >"$copy" 2>/dev/null) && [[ -s "$copy" ]] || {
    rm -f "$copy"
    die "Could not read the current kubeconfig context."
  }
  export KUBECONFIG="$copy" K8S_BREAK_FIX_KUBECONFIG_PINNED=1
}

# Never touch any cluster other than the configured lab context.
require_lab_context() {
  local current
  pin_kubeconfig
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
# One rule decides ownership: the namespace is ours only if its UID is the one
# the API server returned when this lab created it. A UID is never reused and
# cannot be copied, unlike a name, a label or an annotation. It is recorded once,
# right after the creation, and never deduced later from the cluster. If the
# record is missing, unreadable or malformed, or the UID is another one, nothing
# is deleted: reset stops and prints the command to do it by hand.
NS_UID_FILE="${STATE_DIR}/namespace-uid"
UID_FORMAT='^[A-Za-z0-9-]+$'

# The value of the namespace's scenario label. Not the name: a learner who lists
# the labels in blind mode would read the diagnosis there.
scenario_label() { # <scenario>
  printf 's-%s\n' "$(printf '%s' "$1" | sha256sum | cut -c1-12)"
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

# Creates the namespace in one exclusive operation: `kubectl create` fails if it
# already exists (or the API does not answer), so one is never adopted. The
# record of an earlier namespace is replaced only after that succeeded, when the
# earlier one is certainly gone.
create_owned_namespace() { # <ns> <scenario>
  local uid deadline
  uid="$(
    kubectl create -f - -o jsonpath='{.metadata.uid}' <<YAML
apiVersion: v1
kind: Namespace
metadata:
  name: $1
  labels:
    app.kubernetes.io/part-of: k8s-break-fix-lab
    k8s-break-fix-lab/scenario: $(scenario_label "$2")
YAML
  )" || return 1
  [[ "$uid" =~ $UID_FORMAT ]] || return 1
  if ! write_record "$NS_UID_FILE" "$uid"; then
    # Without a record no reset could ever delete it, but here the UID is still
    # known for certain: undo the creation now.
    log "Cannot record the UID of namespace $1 in ${NS_UID_FILE}; deleting the namespace again."
    delete_namespace_by_uid "$1" "$uid" || log "That failed too. Delete it yourself: kubectl delete namespace $1"
    return 1
  fi
  # A bare pod is refused until the namespace has its default ServiceAccount, which
  # takes some seconds on a cluster that has just started.
  deadline=$((SECONDS + ${SERVICEACCOUNT_TIMEOUT:-60}))
  until kubectl -n "$1" get serviceaccount default >/dev/null 2>&1; do
    ((SECONDS < deadline)) || {
      log "Namespace $1 was created, but it has no default ServiceAccount yet."
      return 1
    }
    sleep 1
  done
}

# Asks the API server to delete namespace <ns>, only if its UID is <uid> (a
# precondition the server checks): one that took the name is never deleted.
delete_namespace_by_uid() { # <ns> <uid>
  [[ "$2" =~ $UID_FORMAT ]] || return 1
  kubectl delete --raw "/api/v1/namespaces/$1" -f - >/dev/null <<JSON
{"kind":"DeleteOptions","apiVersion":"v1","preconditions":{"uid":"$2"}}
JSON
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

# Call before reporting "not fixed" because of a request from the pod "client":
# a failed kubectl exec looks the same as a failed request, but proves nothing
# about the Service. A local command in the pod tells them apart. Exits 2.
require_client_exec() { # <ns>
  local why
  why="$(kubectl -n "$1" exec client -- true 2>&1 >/dev/null)" && return 0
  printf 'ERROR: kubectl exec into client fails, so the check proves nothing: %s\n' "${why:-no message}" >&2
  exit 2
}

# Returns 0 only on positive evidence: wget ran in the pod "client", failed, and
# printed exactly <line>. A kubectl exec or API error is never evidence of a
# break, and neither is another wget error (e.g. a refusal by 127.0.0.1).
client_error_is() { # <ns> <host> <line>
  local o rc=0
  o="$(kubectl -n "$1" exec client -- wget -qO- -T 3 "http://$2/" 2>&1)" || rc=$?
  ((rc != 0)) && grep -qxF -- "$3" <<<"$o"
}

# ONE read of namespace <ns>. Sets NS_STATE to "absent", "ours" (this scenario's
# label and the recorded UID) or "foreign" (another label; logged), and NS_UID.
# A failed lookup is an error, never "absent". This scenario's label with any
# doubt about the UID is an error too, and the record is left as it is.
read_scenario_namespace() { # <ns> <scenario>
  local info label recorded why=""
  NS_STATE=absent NS_UID=""
  info="$(kubectl get namespace "$1" --ignore-not-found \
    -o jsonpath='{.metadata.uid}|{.metadata.labels.k8s-break-fix-lab/scenario}')" ||
    die "Cannot read namespace $1 (is the API server reachable?); state not changed."
  if [[ -z "$info" ]]; then
    forget_namespace
    return 0
  fi
  IFS='|' read -r NS_UID label <<<"$info"
  [[ "$NS_UID" =~ $UID_FORMAT ]] || die "Namespace $1 was read without a valid UID; state not changed."
  if [[ "$label" != "$(scenario_label "$2")" ]]; then
    NS_STATE=foreign
    log "Namespace $1 exists but was not created by $2 (label: '${label:-none}'); left untouched."
    return 0
  fi
  if ! recorded="$(read_record "$NS_UID_FILE")"; then
    why="there is no valid record of the namespace this lab created"
  elif [[ ! "$recorded" =~ $UID_FORMAT ]]; then
    why="the record is malformed"
  elif [[ "$recorded" != "$NS_UID" ]]; then
    why="this lab created the one with UID ${recorded}"
  fi
  [[ -z "$why" ]] ||
    die "Namespace $1 (UID ${NS_UID}) has the label of $2, but ${why} (${NS_UID_FILE}); left untouched. If it is not somebody else's, delete it yourself: kubectl delete namespace $1"
  # shellcheck disable=SC2034  # used by the reset.sh scripts
  NS_STATE=ours
}

# For the verify.sh scripts: exits 2 unless namespace <ns> is the one this scenario
# created, by its recorded UID. One with the same name and label proves nothing.
# Call it before looking at the workload and again right before "recovered".
require_scenario_namespace() { # <ns> <scenario>
  read_scenario_namespace "$1" "$2"
  [[ "$NS_STATE" == ours ]] || {
    printf 'ERROR: the namespace %s of this scenario was not found. Run ./inject.sh first.\n' "$1" >&2
    exit 2
  }
}

# Reads the "<kind>|<uid>" lines printed when a workload was created and prints
# the UID of its only object of that kind. A later patch tests it, so an object
# that took the name is never changed.
created_uid() { # <kind>
  local uid
  uid="$(sed -n "s/^$1|//p")"
  [[ "$uid" =~ $UID_FORMAT ]] && printf '%s\n' "$uid"
}

# Prints a map of an object in <ns> as sorted key=value lines.
map_lines() { # <ns> <object> <field>
  kubectl -n "$1" get "$2" -o go-template="{{range \$k, \$v := ${3}}}{{\$k}}={{\$v}}{{\"\\n\"}}{{end}}" | sort
}

# Returns 0 if every key=value of Service web's selector is in the Deployment's
# pod template labels, so pods created later match too | 1 not | 2 could not look.
web_selector_survives() { # <ns>
  local selector template
  selector="$(map_lines "$1" service/web .spec.selector)" || return 2
  template="$(map_lines "$1" deployment/web .spec.template.metadata.labels)" || return 2
  [[ -n "$selector" ]] && ! grep -qvxF -f <(printf '%s\n' "$template") <<<"$selector"
}

# For the resets of Labs 6, 8 and 9 after their check failed. The namespace is
# kept, so the next reset can check again, unless the user asks to give up:
# everything those labs change is inside it, so deleting it (only by its recorded
# UID) undoes them. Returns only if the check passed or the user gave up.
keep_namespace_unless_abandoned() { # <ns> <exit code of verify.sh>
  (($2 != 0)) || return 0
  if [[ "${K8S_BREAK_FIX_ABANDON:-}" == 1 ]]; then
    log "Giving up: namespace $1 is deleted with the changes made in it."
    return 0
  fi
  log "Verification failed; namespace $1 kept so the next reset can check again."
  log "To give up and discard your changes in it, run the same reset with K8S_BREAK_FIX_ABANDON=1."
  exit "$2"
}

# Forgets the namespace once it is gone. If that fails, the old UID stays: it is
# harmless, because no other namespace can ever have it.
forget_namespace() { rm -f "$NS_UID_FILE" 2>/dev/null || true; }

# Deletes the namespace <ns> whose UID is <uid> and waits until it is gone.
delete_scenario_namespace() { # <ns> <uid> <timeout in seconds>
  local now deadline
  if ! delete_namespace_by_uid "$1" "$2"; then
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
  forget_namespace
  log "Namespace $1 deleted."
}

# An interrupted inject, or a learner who deletes an object, can leave the scenario's
# namespace without all of its workload. Then there is nothing to restore or verify, and the namespace would
# block every later inject. Returns 0 after deleting such a namespace, 1 if the
# workload is complete. A failed lookup is an error, never "missing".
# Call it only when read_scenario_namespace said "ours".
delete_incomplete_workload() { # <ns> <uid> <timeout in seconds>
  local workload
  workload="$(kubectl -n "$1" get deployment/web service/web pod/client --ignore-not-found -o name)" ||
    die "Cannot read the workload in $1 (is the API server reachable?); state not changed."
  (($(grep -c . <<<"$workload") < 3)) || return 1
  log "The workload in $1 is incomplete (interrupted injection, or an object was deleted); deleting the namespace this scenario created."
  delete_scenario_namespace "$1" "$2" "$3"
}

# --- Test pods of verify.sh (Labs 3, 5, 8, 9 and 11) ------------------------------
# Each run labels its pods with a unique id. The id is recorded BEFORE the pods
# are created and forgotten only once their deletion succeeded, so pods left by
# a failed cleanup or an interrupted verify are deleted by the next one.
PROBE_FILE="${STATE_DIR}/verify-pods"

record_probe() { # <id>
  # Whatever is still recorded must be cleaned up first, never overwritten.
  [[ ! -e "$PROBE_FILE" ]] && write_record "$PROBE_FILE" "$1"
}

# Deletes the pods of every recorded id (and only those), in the two namespaces
# where a verify.sh creates them. The whole record is
# checked before anything is deleted: if it is not valid, nothing is, and it is
# left as it is. Returns 1 then, and also if a deletion failed (those ids stay
# recorded).
delete_recorded_probes() {
  local ids id ns left=""
  [[ -e "$PROBE_FILE" ]] || return 0
  ids="$(read_record "$PROBE_FILE")" || return 1
  while IFS= read -r id; do
    [[ "$id" =~ ^[0-9]+-[0-9]+-[0-9]+$ ]] || return 1
  done <<<"$ids"
  while IFS= read -r id; do
    for ns in default break-fix-app; do
      kubectl delete pod -n "$ns" -l "k8s-break-fix-lab/probe=${id}" --ignore-not-found --wait=false >/dev/null 2>&1 </dev/null || {
        left+="${left:+$'\n'}${id}"
        break
      }
    done
  done <<<"$ids"
  if [[ -n "$left" ]]; then
    write_record "$PROBE_FILE" "$left" || true
    return 1
  fi
  rm -f "$PROBE_FILE"
}

# Creates a pod from the template of Deployment web in <ns> and waits until it is Ready.
# It has none of the template's labels, so the Service never uses it. Sets TEMPLATE_POD.
# Delete it with delete_recorded_probes. Returns 0 Ready | 1 it did not become Ready |
# 2 could not look.
template_pod_becomes_ready() { # <ns> <timeout in seconds>
  local id state
  id="$(date +%s)-$$-${RANDOM}"
  TEMPLATE_POD="break-fix-template-check-${id}"
  record_probe "$id" || return 2
  kubectl -n "$1" get deployment web -o json | python3 -c '
import json, sys
name, namespace, probe = sys.argv[1:]
spec = json.load(sys.stdin)["spec"]["template"]["spec"]
spec["terminationGracePeriodSeconds"] = 0
labels = {"app.kubernetes.io/part-of": "k8s-break-fix-lab", "k8s-break-fix-lab/probe": probe}
print(json.dumps({"apiVersion": "v1", "kind": "Pod", "spec": spec,
                  "metadata": {"name": name, "namespace": namespace, "labels": labels}}))
' "$TEMPLATE_POD" "$1" "$id" | kubectl create -f - >/dev/null || return 2
  kubectl -n "$1" wait pod "$TEMPLATE_POD" --for=condition=Ready --timeout="${2}s" >/dev/null 2>&1 && return 0
  # A failed wait can also be a lost connection: only a pod that was read and is
  # not Ready counts.
  state="$(kubectl -n "$1" get pod "$TEMPLATE_POD" -o jsonpath='{.metadata.name}/{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)" || return 2
  [[ "$state" == "$TEMPLATE_POD/"* && "$state" != */True ]] && return 1
  return 2
}

# Prints the node's Ready condition status: True, False or Unknown.
node_ready_status() {
  kubectl get node "$1" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'
}

# Evidence for the injects of the node scenarios. Prints the status and returns 0
# only if it was read successfully and is False or Unknown: a failed read, or any
# other text, is never "NotReady".
node_not_ready_status() {
  local status
  status="$(node_ready_status "$1" 2>/dev/null)" || return 1
  [[ "$status" == False || "$status" == Unknown ]] && printf '%s' "$status"
}

# Returns 0 only if ssh worked and service <name> is inactive on <node>. The
# remote "|| true" hides only the exit code of systemctl (3 for an inactive
# service), so any other exit code is ssh itself failing.
service_is_inactive() { # <node> <service>
  local state
  state="$(lab_ssh "$1" "systemctl is-active $2 || true" 2>/dev/null)" || return 1
  [[ "$state" == inactive ]]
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
  mv -fT "$tmp" "$STATE_FILE"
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

# Sets NODE for the verify.sh and reset.sh of the worker scenarios. Without an
# argument it is the node this scenario broke last, else node01: after a manual fix
# that verify.sh accepted, the reset must still clean up that same node. While the
# injection is pending, a different node is refused: checking a healthy one would say
# "recovered" while the broken one stays broken. Call it with the lab lock held.
resolve_node() { # <scenario> <node argument, may be empty>
  local recorded="" last=""
  if [[ "$(state_get scenario)" == "$1" ]]; then
    last="$(state_get node)"
    case "$(state_get status)" in injecting | active | failed) recorded="$last" ;; esac
  fi
  [[ -z "$recorded" || -z "$2" || "$2" == "$recorded" ]] ||
    die "The active injection of this scenario is on ${recorded}, not on $2. Run it again with ${recorded}, or without a node."
  # shellcheck disable=SC2034  # used by the scripts that call this
  NODE="${2:-${last:-node01}}"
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
