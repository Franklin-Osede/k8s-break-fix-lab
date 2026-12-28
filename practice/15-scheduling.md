# 15. Place a pod on a reserved worker

**8 minutes.** Use the [shared setup](README.md) with lab 15 on a disposable cluster. Prepare a dedicated worker with no other workloads. Check the label and taint keys are absent first. Set WORKER to its node name. Do not overwrite an existing value.

```bash
kubectl get node "${WORKER:?set WORKER}" -o yaml
```

After confirming both keys are unused, run the following.

```bash
kubectl label node "$WORKER" cka15=reserved &&
kubectl taint node "$WORKER" cka15=reserved:NoSchedule
```

## Task

Create a pod batch using busybox:1.36 running sleep 3600. Require the reserved label through node affinity and tolerate only the matching exercise taint. Request 100m CPU and 64Mi memory. Limit CPU to 250m and memory to 128Mi. Do not use nodeName or remove the taint.

<details><summary>Check after the timer</summary>

```bash
kubectl -n "$NS" wait --for=condition=Ready pod/batch --timeout=90s
kubectl -n "$NS" get pod batch -o wide
kubectl -n "$NS" get pod batch -o yaml
kubectl -n "$NS" describe pod batch
```

Check the assigned worker, required affinity, exact toleration, requests and limits. Look for a Scheduled event from the scheduler. Ignore automatic system tolerations.

</details>

## Cleanup

Delete batch. Confirm both exercise values are unchanged and remove only the label and taint you added.

```bash
kubectl taint node "$WORKER" cka15:NoSchedule-
kubectl label node "$WORKER" cka15-
```

Next attempt: omit the toleration, identify the scheduling event and correct the spec.
