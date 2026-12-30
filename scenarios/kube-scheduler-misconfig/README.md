# kube-scheduler-misconfig

## Symptom

After injection, the Deployment `web` in the namespace `break-fix-app` has only one of its
two replicas ready. The other pod stays `Pending`. Every node is `Ready` and `kubectl`
works.

This scenario targets the control-plane node, so run its scripts **on the control plane**.
It is meant for a lab with a single control-plane node.

## Goal

Get both replicas running, with a fix that also works for pods created later. Do not place
the pod on a node by hand, delete the namespace, re-run `kubeadm init` or restore a snapshot.

## Run

```bash
export K8S_BREAK_FIX_LAB=1
./inject.sh [node]    # break it (default node: this machine)
./verify.sh [node]    # check your fix (VERIFY_TIMEOUT=120 by default)
./reset.sh [node]     # give up and restore the healthy state
```

`inject.sh` refuses to start while the namespace `break-fix-app` exists. After a manual fix
and `scripts/random.sh check`, run `scripts/random.sh reset` (or `./reset.sh`) to remove it.

If you changed the same place yourself and it still does not work, `reset.sh` leaves your edit
and says so. Put back the original, saved before the break, and run `reset.sh` again.

<details><summary>Command (spoiler: it names what was changed)</summary>

```bash
sudo cp /var/lib/k8s-break-fix/kube-scheduler-misconfig/kube-scheduler.yaml.orig /etc/kubernetes/manifests/kube-scheduler.yaml
```

</details>
