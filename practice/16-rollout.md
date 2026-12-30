# 16. Undo a stalled release

**8 minutes.** Use the [shared setup](README.md) with lab 16. Allow capacity for three small pods.

```bash
kubectl -n "$NS" create deployment web --image=nginx:1.27-alpine --replicas=2
kubectl -n "$NS" rollout status deployment/web --timeout=120s
kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.uid}{"\n"}'
```

Record the UID. Configure a rolling update that keeps both replicas available and allows one extra pod. Start a watch in a second terminal in the same context and namespace. Change the image to registry.invalid/cka16/web:missing. Identify why the rollout stalls and write down the event that proves it, because the failed pod goes away with the rollback. Then undo the release using rollout history. Do not recreate the Deployment.

<details><summary>Check after the timer</summary>

```bash
kubectl -n "$NS" rollout history deployment/web
kubectl -n "$NS" rollout status deployment/web --timeout=90s
kubectl -n "$NS" get deployment web -o yaml
kubectl -n "$NS" get rs,pods
```

Expect the original UID and image, two updated and available replicas, zero replicas on the failed revision and a new revision for the rollback. Check the watch for availability throughout. Your notes have the failed pull event.

</details>

Next attempt: pause the rollout, stage two changes and resume it as one revision.
