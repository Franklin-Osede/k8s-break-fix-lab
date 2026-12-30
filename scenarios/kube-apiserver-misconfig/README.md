# kube-apiserver-misconfig

## Symptom

After injection, `kubectl` commands fail: the client cannot reach the API server. The
change can take up to about a minute to appear.

This scenario targets the control-plane node, so run its scripts **on the control plane**.
It is meant for a lab with a single control-plane node.

## Goal

Get the API server answering again without re-running `kubeadm init`, restoring a
snapshot or re-creating the node.

## Run

```bash
export K8S_BREAK_FIX_LAB=1
./inject.sh [node]    # break it (default node: this machine)
./verify.sh [node]    # check your fix (VERIFY_TIMEOUT=180 by default)
./reset.sh [node]     # give up and restore the healthy state
```

A kubelet that restarts while the API server is down can miss a repair made afterwards. If
you restarted it before the repair, restart it once more after it. `reset.sh` does so itself.

If you changed the same place yourself and it still does not work, `reset.sh` leaves your edit
and says so. Put back the original, saved before the break, and run `reset.sh` again.

<details><summary>Command (spoiler: it names what was changed)</summary>

```bash
sudo cp /var/lib/k8s-break-fix/kube-apiserver-misconfig/kube-apiserver.yaml.orig /etc/kubernetes/manifests/kube-apiserver.yaml
```

</details>
