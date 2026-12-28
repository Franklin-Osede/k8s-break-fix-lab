# 12. Read pods without reading secrets

**7 minutes.** Use the [shared setup](README.md) with lab 12. You need permission to impersonate service accounts. An impersonation error invalidates the check.

Create a ServiceAccount named inspector. Bind a namespaced Role named pod-reader to that account only, using a RoleBinding named inspect. Grant get, list and watch on core pods. Grant nothing else. Do not edit existing roles or bindings.

<details><summary>Check after the timer</summary>

```bash
who="system:serviceaccount:$NS:inspector"
kubectl -n "$NS" get sa inspector
kubectl -n "$NS" get role/pod-reader rolebinding/inspect -o yaml
for verb in get list watch; do kubectl auth can-i "$verb" pods -n "$NS" --as="$who"; done
kubectl auth can-i delete pods -n "$NS" --as="$who"
kubectl auth can-i get secrets -n "$NS" --as="$who"
kubectl auth can-i get pods --subresource=log -n "$NS" --as="$who"
kubectl auth can-i list pods -n default --as="$who"
```

Expect three yes answers followed by four explicit no answers. Inspect the exact subjects and rules for wildcards. If the account inherits broader permissions, investigate the cluster baseline.

</details>

Next attempt: add permission to read logs without granting exec.
