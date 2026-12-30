# 14. Keep a file across pod replacement

**15 minutes.** Use the [shared setup](README.md) with lab 14 on a disposable cluster. Check that the cluster-wide names below are unused. Pick a schedulable Linux worker. On that worker create a new empty directory /var/tmp/cka14 using mkdir without -p. Stop if it exists. Record the worker hostname label.

```bash
kubectl get nodes -L kubernetes.io/hostname
kubectl get storageclass cka14-local --ignore-not-found
kubectl get pv cka14-data --ignore-not-found
```

## Task

Create a StorageClass cka14-local with provisioner kubernetes.io/no-provisioner and delayed binding. Create a 1Gi local PV cka14-data backed by that directory with Retain, ReadWriteOnce and node affinity to the worker. Request 512Mi with ReadWriteOnce in PVC data using this class. Use a BusyBox 1.36 pod writer running sleep 3600, mounting data at /data. Let the scheduler select the node. Save your pod manifest.

<details><summary>Check after the timer</summary>

```bash
kubectl get sc cka14-local -o yaml
kubectl get pv cka14-data -o yaml
kubectl -n "$NS" get pvc data
kubectl -n "$NS" get pod writer -o wide
kubectl -n "$NS" exec writer -- sh -c 'echo persisted >/data/proof'
kubectl -n "$NS" delete pod writer --wait=true
```

Recreate writer from your saved manifest and wait until Ready.

```bash
kubectl -n "$NS" exec writer -- cat /data/proof
```

Expect persisted on the replacement pod, a Bound claim on cka14-data and placement on the selected worker.

</details>

## Cleanup

Remove /data/proof inside writer. Delete writer, then data. Confirm your PV is Released and no other claim uses the class. Delete only your PV and StorageClass by their exact names. On the worker use rmdir /var/tmp/cka14 to remove the empty directory. Finish the shared cleanup.

Next attempt: explain why a claim with delayed binding can be Pending before a consumer exists.
