# readiness-probe-failing

## Symptom

After injection, the pod `client` in the namespace `break-fix-app` cannot reach the
Service `web` in the same namespace. Every node is `Ready`, and the `client` and `web` pods
are `Running`.

Task: from `client`, restore access to `http://web`.

## Goal

Make `http://web` answer from `client` again, with a fix that keeps working when the `web`
pods are recreated by their Deployment. Keep the readiness probe: removing it is not a
fix. Do not delete the namespace or restore a snapshot.

## Run

```bash
export K8S_BREAK_FIX_LAB=1
./inject.sh [node]    # break it (client runs on [node], default node01)
./verify.sh [node]    # check your fix (VERIFY_TIMEOUT=90 by default)
./reset.sh [node]     # give up and restore the healthy state
```

`inject.sh` refuses to start while the namespace `break-fix-app` exists. After a manual
fix and `scripts/random.sh check`, run `scripts/random.sh reset` (or `./reset.sh`) to
remove it. `reset.sh` deletes the namespace only if this scenario created it.

If your last edit is wrong too, `reset.sh` keeps the namespace. To give up and discard your
changes, run it with `K8S_BREAK_FIX_ABANDON=1`.
