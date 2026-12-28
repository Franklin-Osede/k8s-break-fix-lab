# 13. Restrict HTTP by client identity

**10 minutes.** Use the [shared setup](README.md) with lab 13. Use a cluster with an enforcing policy controller. Flannel alone is insufficient. Leave the reference cluster networking unchanged.

## Prepare

```bash
kubectl -n "$NS" run web --image=nginx:1.27-alpine --labels=app=web
for p in blue red; do
  kubectl -n "$NS" run "$p" --labels="team=$p" --image=busybox:1.36 -- sleep 3600
done
kubectl -n "$NS" wait --for=condition=Ready pod --all --timeout=120s
ip=$(kubectl -n "$NS" get pod web -o jsonpath='{.status.podIP}')
probe() { kubectl -n "$NS" exec "$1" -- wget -T 3 -t 1 -O- "http://$ip/"; }
probe blue
probe red
```

Use IPv4 for this task. Both requests must return the nginx page first.

## Task

Apply a default deny for ingress to all pods here. Allow only pods with team=blue in this namespace to reach app=web over TCP 80. Leave egress unchanged. Keep all pods and labels intact.

<details><summary>Check after the timer</summary>

```bash
kubectl -n "$NS" get networkpolicy -o yaml
kubectl -n "$NS" get pods --show-labels
probe red
probe blue
```

After policy convergence, red must be blocked and blue must still fetch the page. A failed exec or missing pod does not count. Verify the allowed peer does not include other namespaces. If both succeed, check enforcement before changing selectors.

</details>

Next attempt: allow one labelled namespace instead of a local team.
