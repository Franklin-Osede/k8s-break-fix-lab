#!/usr/bin/env bash
# Checks whether the service-wrong-targetport scenario has been fixed.
# Four conditions, all required, twice in a row:
#   1. from client, http://web returns the nginx page,
#   2. the Service has at least one ready endpoint,
#   3. the Service's targetPort is a port the Deployment's container declares,
#      by number or by name, so the fix is in the Service and survives new pods.
#      Declaring ports is optional in Kubernetes: if the container declares none,
#      a number that works is accepted,
#   4. the Service selector matches the Deployment's pod template, so pods created
#      later get the traffic too.
# Usage: ./verify.sh [--once] [node]   (default: the node of the active injection)
#   --once  observe once and answer now, no waiting. Used by selftest.sh.
# Env:   VERIFY_TIMEOUT=<seconds>  total time to wait (default 60)
# Exit:  0 recovered | 1 not fixed | 2 connection/setup error
set -euo pipefail

SCENARIO="service-wrong-targetport"
ONCE=0
if [[ "${1:-}" == "--once" ]]; then
  ONCE=1
  shift
fi
NODE="${1:-}"
TIMEOUT="${VERIFY_TIMEOUT:-60}"
INTERVAL=5
NS="break-fix-app"

# shellcheck source=SCRIPTDIR/../../scripts/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../scripts/lib.sh"

[[ "$TIMEOUT" =~ ^[0-9]+$ ]] || die "VERIFY_TIMEOUT must be a whole number of seconds."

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

passes=0
need=2
deadline=$((SECONDS + TIMEOUT))
if ((ONCE == 1)); then
  need=1
  deadline=$SECONDS
fi
while true; do
  reach=fail
  client_gets_page "$NS" web && reach=ok

  # An API error is exit 2, never "0 endpoints" (which would read as not fixed).
  if ! slices="$(kubectl -n "$NS" get endpointslices -l kubernetes.io/service-name=web \
    -o jsonpath='{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' 2>&1)"; then
    printf 'ERROR: cannot read the EndpointSlices of web: %s\n' "$slices" >&2
    exit 2
  fi
  ready="$(grep -c '^true$' <<<"$slices" || true)"

  if ! target="$(kubectl -n "$NS" get service web -o jsonpath='{.spec.ports[0].targetPort}' 2>&1)" ||
    ! declared="$(kubectl -n "$NS" get deployment web -o jsonpath='{range .spec.template.spec.containers[0].ports[*]}{.name}={.containerPort}{"\n"}{end}' 2>&1)"; then
    printf 'ERROR: cannot read the web Service or Deployment.\n' >&2
    exit 2
  fi
  durable=no
  # One "name=port" line per declared port (the name may be empty).
  while IFS='=' read -r pname pnumber; do
    [[ -n "$target" && ("$target" == "$pnumber" || "$target" == "$pname") ]] && durable=yes
  done <<<"$declared"
  [[ -z "$declared" && "$target" =~ ^[0-9]+$ ]] && durable=yes
  look=0
  web_selector_survives "$NS" || look=$?
  ((look == 0)) || durable=no
  if ((look == 2)); then
    printf 'ERROR: cannot read the web Service or Deployment.\n' >&2
    exit 2
  fi

  if [[ "$reach" == ok && "$ready" -gt 0 && "$durable" == yes ]]; then
    passes=$((passes + 1))
    if ((passes >= need)); then
      # Still the same namespace after all that waiting?
      require_scenario_namespace "$NS" "$SCENARIO"
      printf 'RECOVERED: client reaches http://web, the Service has %s ready endpoint(s), and new web pods will get its traffic.\n' "$ready"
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
    [[ "$reach" == ok ]] || require_client_exec "$NS"
    if [[ "$reach" == ok && "$ready" -gt 0 ]]; then
      printf 'NOT FIXED: client reaches http://web, but the fix would not hold for new web pods.\n'
    else
      printf 'NOT FIXED: client cannot reach http://web (ready endpoints: %s).\n' "$ready"
    fi
    exit 1
  fi
  sleep "$INTERVAL"
done
