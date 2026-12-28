# 20. Upgrade a disposable kubeadm cluster

**35 minutes after preparation.** This exercise changes cluster components. Skip the shared namespace setup. Use a separate throwaway cluster with one control plane, two workers, working DNS and a compatible CNI. Never use the reference VMs. Use an isolated kubeconfig, VM console access and a tested way to restore or recreate the whole cluster.

## Prepare

Choose an installed source version and an available target patch in the next supported minor. Check package repositories and CNI compatibility before the timer. Read the [kubeadm upgrade procedure](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/) for those versions, including any required intermediate patch release. Stop if the target is unsupported. Save an etcd snapshot and the control plane configuration outside the VMs. Record a recovery procedure.

```bash
kubectl config current-context
kubectl cluster-info
kubectl version
kubectl get nodes -o wide
kubectl get pods -A
kubectl get pdb -A
```

Confirm all three nodes belong to the throwaway cluster. Create a test Deployment with two replicas spread across workers, expose it as a Service and confirm a client can resolve its name and fetch its page. Ensure either worker can run the workload alone. Record the initial versions and Service response.

## Task

1. On the control plane, update kubeadm to the chosen target and inspect sudo kubeadm upgrade plan. Confirm the exact version and health checks before applying the upgrade.
2. Follow the version-specific procedure for the control plane, CNI and local kubelet. Drain before upgrading kubelet, restart it and uncordon when healthy.
3. Upgrade one worker at a time using the worker procedure, including kubeadm upgrade node. Respect eviction and disruption protections. Stop on a blocked drain or unexpected outage. Check Ready status and workload availability before moving on.
4. Update kubectl to a compatible version. Restore package holds where applicable. Record versions and elapsed time.

<details><summary>Check after the timer</summary>

```bash
kubectl version
kubectl get nodes -o custom-columns='NAME:.metadata.name,KUBELET:.status.nodeInfo.kubeletVersion,UNSCHEDULABLE:.spec.unschedulable'
kubectl wait --for=condition=Ready nodes --all --timeout=120s
kubectl get --raw='/readyz'
kubectl get pods -A -o wide
```

Check kubeadm version on each machine. Expect the chosen API server and kubelet versions, no cordoned nodes, healthy system components, both replicas available and the original DNS and HTTP probes passing. A successful upgrade command alone is insufficient.

</details>

## Cleanup

Discard or restore only the dedicated exercise VMs. Restore your previous context and verify the node list before continuing. Never try to undo the upgrade by downgrading packages in place.

Next attempt: rehearse a blocked drain and explain which workload prevents eviction.
