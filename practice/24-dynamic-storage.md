# 24. Provision volumes on demand and keep their data

**18 minutes.** Use the [shared setup](README.md) with lab 24. The cluster needs the CSI driver hostpath.csi.k8s.io, and no default StorageClass.

Preparation, before the timer. First look for remains of an earlier attempt or of other work:

```bash
kubectl get storageclass,pv
kubectl get pvc -A
```

Stop if a class is named cka24-something, if a volume belongs to a claim of cka-24, or if a claim of another namespace is Pending: it could take the default class of this lab. Then create the preparation, and wait until pod archive is Ready.

```bash
kubectl get csidrivers
kubectl get storageclass
kubectl -n "$NS" create -f setup/24.yaml
```

1. Create StorageClass cka24-keep for that driver, with parameter kind=fast. It waits for the first consumer, and its volumes survive their claims.
2. Create StorageClass cka24-scratch, the same but its volumes are deleted with their claims. Make it the default class of the cluster.
3. Create claim ledger, 1Gi, in class cka24-keep. Several pods, on any node, must be able to use it at once. Create pods writer and reader with busybox:1.36, sleeping, both with the claim at /data. Pod reader must not be able to write.
4. Create claim temp, 500Mi, without naming a class. Only one pod in the whole cluster may use it at a time. Create pod solo with the claim at /data.
5. Claim old and pod archive belong to a finished project. Delete both, but keep the volume and its data.

<details><summary>Check after the timer</summary>

```bash
kubectl get storageclass
kubectl -n "$NS" get pvc,pods -o wide
kubectl get pv
kubectl -n "$NS" get pvc temp -o jsonpath='{.spec.accessModes}{"\n"}'
kubectl -n "$NS" exec writer -- sh -c 'echo hello >/data/note'
kubectl -n "$NS" exec reader -- cat /data/note
kubectl -n "$NS" exec reader -- touch /data/other
```

Both claims are Bound to volumes that nobody created by hand. The access mode of ledger is ReadWriteMany, because ReadWriteOnce only allows pods of one node. That of temp is ReadWriteOncePod: ReadWriteOnce would let a second pod on the same node use it. Reader prints hello, and touch fails because the file system is read-only. The volume of old is Released with policy Retain. The policy of a volume is copied from its class when it is created, so changing the class later does not save it.

</details>

Cleanup needs care, because retained volumes stay behind. Delete your pods and claims. Then list the volumes whose claim was in your namespace, and set their policy back so that the driver removes them:

```bash
kubectl -n "$NS" delete pod writer reader solo
kubectl -n "$NS" delete pvc ledger temp
kubectl get pv -o custom-columns=NAME:.metadata.name,NS:.spec.claimRef.namespace,CLAIM:.spec.claimRef.name,PHASE:.status.phase
```

Every volume listed for your namespace is from this session, because there were none when you started. For each one, with its name instead of NAME:

```bash
kubectl patch pv NAME -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
```

Last, the classes:

```bash
kubectl delete storageclass cka24-keep cka24-scratch cka24-old
```

Next attempt: bind a new claim to the retained volume and read the old report.
