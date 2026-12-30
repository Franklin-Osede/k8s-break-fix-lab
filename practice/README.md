# Timed CKA practice

I built these tasks to practise creating and changing resources by hand after working through the break-fix scenarios. The time limits are practice targets. No task runs through random.sh or selftest-local.sh.

## Status

| | What it means | Labs 12 to 27 |
| --- | --- | --- |
| Reference solution | The task was solved on a real cluster | DONE, 2026-12-28 and 2026-12-29 |
| Grader | It passed a correct solution and rejected at least two wrong ones on a real cluster | DONE, 2026-12-29 |
| Practised | I did it by hand, without hints and inside the time limit | PENDING for every lab |

The graders and the reference solutions are not in this repository, because they give the answers away. Use the checks in each brief. A missing prerequisite means blocked, not passed. [CKA coverage](../docs/cka-coverage.md) maps each lab to the exam objectives.

## Labs

| Lab | Task | Target | The cluster needs |
| --- | --- | ---: | --- |
| [12](12-rbac.md) | Grant read-only access | 7 min | Admin impersonation |
| [12b](12b-cluster-rbac.md) | Grant access across the cluster | 8 min | Admin impersonation |
| [13](13-policy.md) | Isolate a web server | 10 min | NetworkPolicy enforcement |
| [13b](13b-egress.md) | Filter between namespaces, and what may leave | 12 min | NetworkPolicy enforcement |
| [14](14-storage.md) | Bind a volume and recover data | 15 min | Disposable worker with a local directory |
| [15](15-scheduling.md) | Place a constrained pod | 8 min | Dedicated tainted worker |
| [16](16-rollout.md) | Recover a stalled rollout | 8 min | Room for three small pods |
| [17](17-scaling.md) | Configure and scale a workload | 12 min | Resource metrics API |
| [18](18-routing.md) | Route HTTP through two APIs | 15 min | Ingress and Gateway controllers |
| [19](19-packaging.md) | Helm and Kustomize | 7 + 7 min | Helm |
| [19c](19c-component.md) | Install a cluster component with Kustomize | 10 min | Permission to create cluster roles |
| [20](20-upgrade.md) | Upgrade a kubeadm cluster | 35 min | Separate disposable cluster |
| [21](21-operator.md) | Inspect CRDs and use an operator | 12 min | cert-manager |
| [21b](21b-operator-helm.md) | Install and configure an operator with Helm | 15 min | Helm, cert-manager |
| [22](22-build-cluster.md) | Build a cluster with kubeadm | 45 min | Two empty machines of its own |
| [23](23-high-availability.md) | Build a highly available control plane | 45 min | Four machines of its own |
| [24](24-dynamic-storage.md) | Provision volumes on demand | 18 min | CSI hostpath driver, no default StorageClass |
| [25](25-observe.md) | Read logs and metrics, repair a dying container | 15 min | Resource metrics API |
| [26](26-services.md) | Expose workloads with every kind of Service | 15 min | Addresses for LoadBalancer Services |
| [27](27-resilience.md) | Probe a slow application, limit a namespace | 15 min | Nothing else |

## Getting the files

On the Mac, use the [repository sync procedure](../README.md#sync-from-the-mac) from the branch containing these files. It copies tracked files to controlplane. In a fresh shell on that VM, start in ~/k8s-break-fix-lab. Do not run random.sh during these exercises. It selects only the break-fix scenarios.

## Before the timer

Use a disposable training cluster with admin access, kubectl, and access to the exercise images. Use Bash on the control plane. The checks assume the cluster domain cluster.local and IPv4 addresses. Start in the repository root. Finish and clean up any active break-fix scenario first. Leave the normal cluster alone for exercises that require different infrastructure.

Run these commands in the same shell for each lab except 20, 22 and 23. Replace 12 with the lab number. Inspect the context and nodes before creating anything.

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

Follow any lab-specific cleanup first. Inspect the namespace and confirm that it still contains only your exercise. Delete it only if you created it this session. Labs 20, 22 and 23 do not use a namespace of this kind.

```bash
kubectl config current-context
kubectl get namespace "$NS" -o custom-columns=NAME:.metadata.name,UID:.metadata.uid
kubectl -n "$NS" get all
```

This list is partial: get all leaves out ConfigMaps, Secrets, claims, policies, routes and custom resources. To see everything the deletion removes:

```bash
kubectl api-resources --verbs=list --namespaced -o name | grep -v '^events' | xargs -n1 kubectl -n "$NS" get --ignore-not-found --show-kind --no-headers
```

After confirming the identity, run the cleanup separately. It also removes the folder with your answers, if the lab used one, so save them first if you want to keep them. The next attempt starts without them.

```bash
kubectl delete namespace "$NS" --wait=true && rm -rf ~/"${NS:?}" && cd ..
```
