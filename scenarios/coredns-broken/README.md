# coredns-broken

## Symptom

After injection, the pod `client` in the namespace `break-fix-app` cannot reach the
Service `web` in the same namespace. Every node is `Ready`, and the `client` and `web` pods
are `Running`.

Task: from `client`, restore access to `http://web`.

## Goal

Make `http://web` answer from `client` again, by name. The repair must work for the whole
cluster, not only for `client`: a pod in any namespace must be able to resolve
`web.break-fix-app.svc.cluster.local`. (The short name `web` only works inside
`break-fix-app`.)
Do not delete the namespace, recreate pods with hard-coded IPs or host entries, or restore
a snapshot.

## Run

```bash
export K8S_BREAK_FIX_LAB=1
./inject.sh [node]    # break it (client runs on [node], default node01)
./verify.sh [node]    # check your fix (VERIFY_TIMEOUT=120 by default)
./reset.sh [node]     # give up and restore the healthy state
```

Run the scripts on the control plane. `inject.sh` refuses to start while the namespace
`break-fix-app` exists. After a manual fix and `scripts/random.sh check`, run
`scripts/random.sh reset` (or `./reset.sh`) to remove it.

If you changed the same place yourself and it still does not work, `reset.sh` leaves your edit
and says so. Put back the original, saved before the break, and run `reset.sh` again.

<details><summary>Command (spoiler: it names what was changed)</summary>

```bash
kubectl -n kube-system create configmap coredns --from-file=Corefile="$HOME/.k8s-break-fix/coredns-broken/Corefile.orig" \
  --dry-run=client -o yaml | kubectl replace -f -
```

</details>
