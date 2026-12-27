# kube-proxy-broken

## Symptom

After injection, the pod `client` in the namespace `break-fix-app` (on the chosen worker)
cannot reach the Service `web` in the same namespace. Every node is `Ready`, and the
`client` and `web` pods are `Running` and `Ready`.

Task: from `client`, restore access to `http://web`.

## Goal

Make `http://web` answer from `client` again, with a fix that also works for Services
created later and on every node. Do not delete the namespace or restore a snapshot.

## Run

```bash
export K8S_BREAK_FIX_LAB=1
./inject.sh [node]    # break it (client runs on [node], default node01)
./verify.sh [node]    # check your fix (VERIFY_TIMEOUT=120 by default)
./reset.sh [node]     # give up and restore the healthy state
```

This scenario changes a cluster component (the `kube-proxy` DaemonSet in `kube-system`):
`inject.sh` refuses to start if that DaemonSet already has an affinity, and `reset.sh`
only removes the affinity if it is exactly the one `inject.sh` added and the DaemonSet
carries the annotation `k8s-break-fix-lab/injection` that was added with it, with the value
`inject.sh` recorded in `~/.k8s-break-fix/kube-proxy-broken-mark`. If the
DaemonSet's spec changed after the injection (also by `kubectl rollout restart`),
`reset.sh` cannot tell whose affinity it is: it leaves it and prints the command to
remove it. `inject.sh` refuses
to start while the namespace `break-fix-app` exists. After a manual fix and
`scripts/random.sh check`, run `scripts/random.sh reset` (or `./reset.sh`) to remove it.
