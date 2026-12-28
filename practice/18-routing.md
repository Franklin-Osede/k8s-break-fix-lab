# 18. Route traffic with Ingress and Gateway API

**15 minutes.** Use the [shared setup](README.md) with lab 18. Use a disposable cluster with an active Ingress controller, Gateway API v1 and an existing HTTP Gateway whose listener allows routes from this namespace. Record the IngressClass, Gateway namespace, name, listener and reachable HTTP addresses. Stop if either controller is missing. Do not edit shared listeners.

```bash
kubectl get ingressclass
kubectl get gateways.gateway.networking.k8s.io -A
kubectl -n "$NS" create deployment web --image=nginx:1.27-alpine
kubectl -n "$NS" expose deployment web --port=80
kubectl -n "$NS" rollout status deployment/web --timeout=120s
kubectl -n "$NS" exec deployment/web -- sh -c 'echo cka18 >/usr/share/nginx/html/index.html'
```

## Task

Create Ingress classic for classic.cka18.test and HTTPRoute modern for modern.cka18.test. Both should route the path prefix / to Service web on port 80. Select the actual IngressClass and attach modern to the intended Gateway listener. Use a listener that accepts the test hostname.

<details><summary>Check after the timer</summary>

Set INGRESS_URL and GATEWAY_URL to the reachable HTTP base URLs including port. No public DNS record is required.

```bash
kubectl -n "$NS" describe ingress classic
kubectl -n "$NS" get httproute modern -o yaml
curl -fsS -H 'Host: classic.cka18.test' "${INGRESS_URL:?set INGRESS_URL}/"
curl -fsS -H 'Host: modern.cka18.test' "${GATEWAY_URL:?set GATEWAY_URL}/"
```

Both responses must contain cka18. Inspect the intended route parent for Accepted=True and ResolvedRefs=True on the current generation. If the pod restarted, restore the test marker before probing.

</details>

Next attempt: deliberately reference a missing Service and identify the route condition that changes.
