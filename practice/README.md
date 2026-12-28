# Timed CKA practice

I built these tasks to practise creating and changing resources by hand after working through the break-fix scenarios. The time limits are practice targets. No task runs through random.sh or selftest-local.sh.

**Status:** All ten briefs are available. Live validation is PENDING for every task. A missing prerequisite means blocked, not passed.

| Lab | Task | Target | Extra prerequisite |
| --- | --- | ---: | --- |
| [12](12-rbac.md) | Grant read-only access | 7 min | Admin impersonation |
| [13](13-policy.md) | Isolate a web server | 10 min | NetworkPolicy enforcement |
| [14](14-storage.md) | Bind a volume and recover data | 15 min | Disposable worker with a local directory |
| [15](15-scheduling.md) | Place a constrained pod | 8 min | Dedicated tainted worker |
| [16](16-rollout.md) | Recover a stalled rollout | 8 min | Two schedulable replicas |
| [17](17-scaling.md) | Configure and scale a workload | 12 min | Resource metrics API |
| [18](18-routing.md) | Route HTTP through two APIs | 15 min | Ingress and Gateway controllers |
| [19](19-packaging.md) | Helm and Kustomize | 7 + 7 min | Helm |
| [20](20-upgrade.md) | Upgrade a kubeadm cluster | 35 min | Separate disposable cluster |
| [21](21-operator.md) | Inspect CRDs and use an operator | 12 min | cert-manager |

## Getting the files

On the Mac, use the [repository sync procedure](../README.md#sync-from-the-mac) from the branch containing these files. It copies tracked files to controlplane. In a fresh shell on that VM, start in ~/k8s-break-fix-lab. Do not run random.sh during these exercises. It selects only the break-fix scenarios.

## Before the timer

Use a disposable training cluster with admin access, kubectl, and access to the exercise images. Use Bash on the control plane. Start in the repository root. Finish and clean up any active break-fix scenario first. Leave the normal cluster alone for exercises that require different infrastructure.

Run these commands in the same shell for each lab except 20. Replace 12 with the lab number. Inspect the context and nodes before creating anything.

```bash
cd practice
lab=12
export NS="cka-$lab"
kubectl config current-context
kubectl get nodes -o wide
kubectl create namespace "$NS" && kubectl get namespace "$NS" -o custom-columns=NAME:.metadata.name,UID:.metadata.uid
```

If creation fails, stop. Never reuse or remove a namespace you did not create. Before deleting anything, check that the context and namespace UID still match your initial session. Record them after creation. Use explicit namespaces and keep your answers outside this repository. Do the preparation in the brief, then start the timer. Stop when you have verified the outcome. Open the checks afterwards. Commands show evidence for you to assess manually. An error reaching the API is never evidence that access is denied or a resource is absent.

## After each attempt

Record the result in your own notes. Mark a pass only when every condition holds. Repeat with a different constraint a few days later. Try a mixed timed session after Lab 16.

| Lab | Attempt | Elapsed | Hints | Pass or gap | Decisive observation | Next variation |
| --- | --- | --- | --- | --- | --- | --- |
| | | | | | | |

Follow any lab-specific cleanup first. Inspect the namespace and confirm that it still contains only your exercise. Delete it only if you created it this session. Lab 20 has its own teardown.

```bash
kubectl config current-context
kubectl get namespace "$NS" -o custom-columns=NAME:.metadata.name,UID:.metadata.uid
kubectl -n "$NS" get all
```

After confirming the identity, run the cleanup separately.

```bash
kubectl delete namespace "$NS" --wait=true && cd ..
```
