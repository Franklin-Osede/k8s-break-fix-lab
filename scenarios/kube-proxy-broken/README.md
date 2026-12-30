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

`inject.sh` refuses to start while the namespace `break-fix-app` exists. After a manual fix
and `scripts/random.sh check`, run `scripts/random.sh reset` (or `./reset.sh`) to remove it.
`reset.sh` undoes only its own change. If it finds something it does not recognise, it leaves
it and prints the command to remove it.
