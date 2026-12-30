# 13b. Filter traffic between namespaces, and what may leave

**12 minutes.** Use the [shared setup](README.md) with lab 13b. Use a cluster with an enforcing policy controller.

Preparation, before the timer:

```bash
kubectl -n "$NS" create -f setup/13b.yaml
kubectl create namespace "$NS-partner" &&
  kubectl label namespace "$NS-partner" access=partner &&
  kubectl -n "$NS-partner" create -f setup/13b-partner.yaml
kubectl -n "$NS" wait --for=condition=Ready pod --all --timeout=120s
kubectl -n "$NS-partner" wait --for=condition=Ready pod --all --timeout=120s
```

If the partner namespace already exists, stop: it is not yours. Your namespace has pods api (app=api), with a Service of the same name, and worker (app=worker). The partner namespace has pods caller (role=caller) and guest (role=guest).

Create NetworkPolicies only in your namespace, so that:

1. Pod api accepts TCP 80 from worker, and from pods with role=caller in any namespace labelled access=partner. It accepts nothing else.
2. Pod worker can reach api on TCP 80 and send DNS queries to the CoreDNS pods, over UDP and TCP. It can reach nothing else.

Traffic between a pod and its own node, or from a pod to itself, is not governed by policies. Do not change pods, labels or namespaces.

<details><summary>Check after the timer</summary>

```bash
ip=$(kubectl -n "$NS" get pod api -o jsonpath='{.status.podIP}')
kubectl -n "$NS" exec worker -- wget -T 3 -qO- http://api
kubectl -n "$NS-partner" exec caller -- wget -T 3 -qO- "http://$ip"
kubectl -n "$NS-partner" exec guest -- wget -T 3 -qO- "http://$ip"
kubectl -n "$NS" exec worker -- wget -T 3 -qO- http://kubernetes.default.svc.cluster.local:443
kubectl -n "$NS" get networkpolicy -o yaml
```

The first two requests return the page. The last two time out. If worker reports a bad address instead, its DNS queries are blocked. In the policy of api, look at the dashes: a namespace selector and a pod selector in the same item mean both, and in separate items they mean either.

</details>

Cleanup also needs the partner namespace. Confirm that you created it, then:

```bash
kubectl delete namespace "$NS-partner"
```

Next attempt: add a default deny for ingress and egress first, and repair only what the task needs.
