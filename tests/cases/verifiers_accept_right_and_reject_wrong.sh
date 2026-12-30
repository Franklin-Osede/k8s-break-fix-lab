#!/usr/bin/env bash
# Every break-fix verify.sh accepts the repaired cluster and rejects two different
# wrong or incomplete repairs with exit 1 (docs/cka-coverage.md relies on this).
source "$(dirname "$0")/_lib.sh"
export VERIFY_INTERVAL=1 VERIFY_STABLE=0
seed_corefile
seed_scheduler_manifest
good="$(cat "$SCHEDULER_MANIFEST")"
check() { # <lab> <expected> <what> [NAME=value...]
  local lab="$1" want="$2" what="$3" args=(--once) rc=0 out
  shift 3
  [[ "$lab" != kube-apiserver-misconfig && "$lab" != kube-scheduler-misconfig ]] || args+=(controlplane)
  seed_active "$lab" "${args[1]:-node01}"
  out="$(env "$@" "$R/scenarios/$lab/verify.sh" "${args[@]}" 2>&1)" || rc=$?
  expect_eq "$rc" "$want" "$lab: $what: $out"
}
for lab in kubelet-down kubelet-misconfig; do
  check "$lab" 0 "repaired" X=
  check "$lab" 1 "Ready, but the kubelet is not running" MOCK_KUBELET=activating
  check "$lab" 1 "the kubelet runs, but the node is NotReady" MOCK_NODE_READY=False
done
check containerd-down 0 "repaired" X=
check containerd-down 1 "Ready, but the runtime does not answer" MOCK_CRI=cri-down
check containerd-down 1 "a new pod does not start" MOCK_WAIT_FAIL=1 MOCK_POD_STATE=Pending/False
check kube-apiserver-misconfig 0 "repaired" X=
check kube-apiserver-misconfig 1 "not ready" MOCK_READYZ_FAIL=1
seed_apiserver_manifest
sed -i 's/--etcd-servers=/--etcd-server=/' "$APISERVER_MANIFEST"
ca() { printf '%s' bGFiLWNsdXN0ZXItY2E= | sha256sum | awk '{print $1}'; }
ca >"$HOME/.k8s-break-fix/cluster-ca-sha256"
check kube-apiserver-misconfig 1 "the API server does not answer" X=
rm "$APISERVER_MANIFEST"
check cni-cross-node 0 "repaired" X=
check cni-cross-node 1 "partial answers between nodes" MOCK_PARTIAL_OK=1
check cni-cross-node 1 "nodes connected, web unreachable" MOCK_WEB_DOWN_ONLY=1
check service-no-endpoints 0 "repaired" X=
check service-no-endpoints 1 "only the running pod matches" MOCK_EXTRA_SELECTOR=temporary=yes
echo other >"$MOCK_STATE/svc-selector"
check service-no-endpoints 1 "another wrong selector" X=
rm "$MOCK_STATE/svc-selector"
check coredns-broken 0 "repaired" X=
check coredns-broken 1 "the name resolves to another address" MOCK_NSLOOKUP=wrong
check coredns-broken 1 "names still fail" DNS_ALWAYS_BROKEN=1
check service-wrong-targetport 0 "repaired" X=
check service-wrong-targetport 1 "only the running pod matches" MOCK_EXTRA_SELECTOR=temporary=yes
echo 9090 >"$MOCK_STATE/svc-target"
check service-wrong-targetport 1 "another wrong port" X=
rm "$MOCK_STATE/svc-target"
check readiness-probe-failing 0 "repaired" X=
check readiness-probe-failing 1 "the probe was removed" MOCK_NO_PROBE=1
check readiness-probe-failing 1 "only the running pod is Ready" MOCK_FRESH_POD=notready
check kube-proxy-broken 0 "repaired" X=
check kube-proxy-broken 1 "the name works, the ClusterIP does not" MOCK_CLUSTERIP_DOWN=1
printf '%s' '{"nodeAffinity":{"requiredDuringSchedulingIgnoredDuringExecution":{"nodeSelectorTerms":[{"matchExpressions":[{"key":"kubernetes.io/hostname","operator":"NotIn","values":["node02"]}]}]}}}' >"$MOCK_STATE/proxy-affinity"
check kube-proxy-broken 1 "missing on another node" X=
rm "$MOCK_STATE/proxy-affinity"
echo 2 >"$MOCK_STATE/web-replicas"
check kube-scheduler-misconfig 0 "repaired" X=
sed -i 's#^\(    - --kubeconfig=.*/\)scheduler\.conf#\1kube-scheduler.conf#' "$SCHEDULER_MANIFEST"
check kube-scheduler-misconfig 1 "the pod was placed by hand" MOCK_WEB_PLACED=1
printf '%s\n' "$good" >"$SCHEDULER_MANIFEST"
echo 1 >"$MOCK_STATE/web-replicas"
check kube-scheduler-misconfig 1 "web was scaled down" X=
