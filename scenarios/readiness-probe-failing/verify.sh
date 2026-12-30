#!/usr/bin/env bash
# Checks whether the readiness-probe-failing scenario has been fixed.
# The first five conditions are required twice in a row, then the sixth once:
#   1. from client, http://web returns the nginx page,
#   2. the Service has at least one ready endpoint,
#   3. the web Deployment still has a readiness probe (removing it is not a fix),
#   4. every replica of the current Deployment template is updated and ready,
#      so the running pods come from the Deployment as it is now,
#   5. the Service selector matches the Deployment's pod template, so pods created
#      later get the traffic too,
#   6. a NEW pod made from that template becomes Ready too. Without it, a file
#      created by hand inside the running container would look like a fix. The
#      pod has none of the template's labels, so the Service never uses it.
# Usage: ./verify.sh [--once] [node]   (default: the node this scenario broke last)
#   --once  observe 1 to 5 once, without waiting for a fix. Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>      total time to wait for 1 to 5 (default 90)
#        VERIFY_POD_TIMEOUT=<seconds>  time for the new pod of 6 (default 60)
# Exit:  0 recovered | 1 not fixed | 2 connection/setup error
set -euo pipefail

SCENARIO="readiness-probe-failing"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-}"
TIMEOUT="${VERIFY_TIMEOUT:-90}"
POD_TIMEOUT="${VERIFY_POD_TIMEOUT:-60}"
INTERVAL=5
NS="break-fix-app"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."
[[ "$POD_TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_POD_TIMEOUT must be a whole number of seconds."

require_lab_context
# One lab operation at a time: no inject or reset can start while this looks at
# the cluster (reset.sh and selftest.sh already hold the lock).
lab_lock
resolve_node "$SCENARIO" "$NODE"

require_scenario_namespace "$NS" "$SCENARIO"
for obj in deployment/web service/web pod/client; do
  kubectl -n "$NS" get "$obj" >/dev/null 2>&1 || {
    printf 'ERROR: %s is missing from %s. Run ./reset.sh, then ./inject.sh.\n' "$obj" "$NS" >&2
    exit 2
  }
done

# Test pods left by an earlier check whose cleanup failed or was interrupted.
delete_recorded_probes || {
  printf 'ERROR: cannot delete the test pods of an earlier check (recorded in %s).\n' "$PROBE_FILE" >&2
  exit 2
}
trap 'delete_recorded_probes || true' EXIT

passes=0
need=2
deadline=$((SECONDS + TIMEOUT))
if ((ONCE == 1)); then
  need=1
  deadline=$SECONDS
fi
while true; do
  reach=fail
  # kubectl exec (so wget) must exit 0 AND the page must be the nginx one: a
  # partial page followed by a wget error is a failure.
  if page="$(kubectl -n "$NS" exec client -- wget -qO- -T 3 "http://web/" 2>/dev/null)" &&
    grep -q 'Welcome to nginx' <<<"$page"; then
    reach=ok
  fi

  # An API error is exit 2, never "0 endpoints" (which would read as not fixed).
  if ! slices="$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' 2>&1)"; then
    printf 'ERROR: cannot read the EndpointSlices of web: %s\n' "$slices" >&2
    exit 2
  fi
  ready="$(grep -c '^true$' <<<"$slices" || true)"

  # Separators keep empty fields: .status.readyReplicas is absent while 0.
  if ! probe="$(kubectl -n "$NS" get deployment web -o jsonpath='{.spec.template.spec.containers[0].readinessProbe}' 2>&1)" ||
    ! rollout="$(kubectl -n "$NS" get deployment web \
      -o jsonpath='{.spec.replicas}/{.status.updatedReplicas}/{.status.readyReplicas}/{.metadata.generation}/{.status.observedGeneration}' 2>&1)"; then
    printf 'ERROR: cannot read the web Deployment.\n' >&2
    exit 2
  fi
  IFS=/ read -r want updated ready_replicas gen observed <<<"$rollout"
  current=no
  [[ -n "$want" && "$updated" == "$want" && "${ready_replicas:-0}" == "$want" &&
    -n "$observed" && "$observed" -ge "${gen:-0}" ]] && current=yes
  has_probe=no
  [[ -n "$probe" ]] && has_probe=yes
  look=0
  web_selector_survives "$NS" || look=$?
  if ((look == 2)); then
    printf 'ERROR: cannot read the web Service or Deployment.\n' >&2
    exit 2
  fi

  if [[ "$reach" == ok && "$ready" -gt 0 && "$has_probe" == yes && "$current" == yes && "$look" == 0 ]]; then
    passes=$((passes + 1))
    if ((passes >= need)); then
      fresh=0
      template_pod_becomes_ready "$NS" "$POD_TIMEOUT" || fresh=$?
      # Not recovered until our own test pod is gone too.
      delete_recorded_probes || fresh=2
      if ((fresh == 1)); then
        printf 'NOT FIXED: client reaches http://web now, but a new pod made from the web Deployment does not become Ready.\n'
        exit 1
      elif ((fresh != 0)); then
        printf 'ERROR: could not create, read or delete a test pod made from the web Deployment, so the check is not complete.\n' >&2
        exit 2
      fi
      # Still the same namespace after all that waiting?
      require_scenario_namespace "$NS" "$SCENARIO"
      printf 'RECOVERED: client reaches http://web, the Service has %s ready endpoint(s), and all %s web replica(s) of the current template are ready with a readiness probe.\n' "$ready" "$want"
      state_mark_recovered "$SCENARIO" "$NODE"
      exit 0
    fi
  else
    passes=0
  fi

  # Out of time, but only if the last check FAILED: a passing check always
  # gets to finish the stability run.
  if ((SECONDS >= deadline && passes == 0)); then
    # Without a probe the answer does not depend on the request.
    [[ "$reach" == ok || "$has_probe" == no ]] || require_client_exec "$NS"
    if [[ "$has_probe" == no ]]; then
      printf 'NOT FIXED: the web Deployment has no readiness probe (removing it is not a fix).\n'
    elif [[ "$reach" == ok && "$ready" -gt 0 && "$look" != 0 ]]; then
      printf 'NOT FIXED: client reaches http://web now, but pods recreated by the web Deployment would not match the Service.\n'
    else
      printf 'NOT FIXED: client cannot reach http://web (ready endpoints: %s, ready replicas: %s/%s).\n' \
        "$ready" "${ready_replicas:-0}" "${want:-?}"
    fi
    exit 1
  fi
  sleep "$INTERVAL"
done
