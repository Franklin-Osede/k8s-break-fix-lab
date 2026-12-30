# 26. Expose workloads with every kind of Service

**15 minutes.** Use the [shared setup](README.md) with lab 26. The cluster must be able to assign IP addresses to LoadBalancer Services. Node port 30090 must be free.

Preparation, before the timer. Wait until every pod is Ready.

```bash
kubectl -n "$NS" create -f setup/26.yaml
kubectl -n "$NS" get pods -o wide
```

Deployment shop serves HTTP on container port 80. Create these Services for its pods:

1. shop, reachable only inside the cluster, on port 8080.
2. shop-node, on port 80 and on port 30090 of every node.
3. shop-lb, on port 80, with an external address.
4. shop-pods, on port 80, headless.

Pod ledger has no labels and must stay that way. Create Service ledger on port 80 without a selector, and an EndpointSlice named ledger-1 that sends its traffic to port 80 of that pod.

<details><summary>Check after the timer</summary>

```bash
kubectl -n "$NS" get services -o wide
kubectl -n "$NS" get endpointslices
kubectl -n "$NS" exec client -- wget -T 3 -qO- http://shop:8080
kubectl -n "$NS" exec client -- wget -T 3 -qO- http://ledger
kubectl -n "$NS" exec client -- nslookup -type=a "shop-pods.$NS.svc.cluster.local"
for node in $(kubectl get nodes -o jsonpath='{.items[*].status.addresses[?(@.type=="InternalIP")].address}'); do
  curl -sS -m 5 -o /dev/null -w "$node %{http_code}\n" "http://$node:30090"
done
kubectl -n "$NS" describe service shop-lb | tail -n 5
curl -sS -m 5 "http://$(kubectl -n "$NS" get service shop-lb -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
```

Expect the nginx page from shop and the external address, 200 from every node, and the word ledger from ledger. The headless name resolves to the addresses of both shop pods, not to a Service address. An external address that stays pending is blocked, not passed: the events of the Service say why, and with no events the cluster probably has no load balancer. In this lab cluster that address answers from the nodes, not from the Mac.

</details>

Next attempt: delete pod ledger, create it again, and repair the traffic.
