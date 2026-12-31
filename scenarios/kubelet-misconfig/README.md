# kubelet-misconfig

## Symptom

After injection, `kubectl get nodes` reports the target node (default `node01`) as
`NotReady`. The status change can take up to about a minute to appear.

## Goal

Bring the node back to `Ready` without deleting, draining or re-joining it, and keep it
`Ready`. `kubectl logs` and `kubectl exec` must work for the pods on it.

## Run

```bash
export K8S_BREAK_FIX_LAB=1
./inject.sh [node]    # break it
./verify.sh [node]    # check your fix (VERIFY_TIMEOUT=90, VERIFY_STABLE=20 by default)
./reset.sh [node]     # give up and restore the healthy state
```

If you changed the same place yourself and it still does not work, `reset.sh` leaves your edit
and says so. Put back the original, saved before the break, and run `reset.sh` again.

<details><summary>Command (spoiler: it names what was changed)</summary>

```bash
node=node01   # the node that was broken
ssh "$node" 'sudo cp /var/lib/k8s-break-fix/kubelet-misconfig/config.yaml.orig /var/lib/kubelet/config.yaml && sudo systemctl restart kubelet'
```

</details>
