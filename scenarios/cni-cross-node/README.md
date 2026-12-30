# cni-cross-node

## Symptom

After injection, the pod `client` in the namespace `break-fix-app` cannot reach the
Service `web` in the same namespace. Every node is `Ready` and every pod is `Running`.

Task: from `client`, restore access to `http://web`.

## Goal

Get pods on different nodes talking to each other again, without deleting, draining or
re-joining a node, moving the pods to the same node, or restoring a snapshot.

## Run

```bash
export K8S_BREAK_FIX_LAB=1
./inject.sh [node]    # break it
./verify.sh [node]    # check your fix (VERIFY_TIMEOUT=120 by default)
./reset.sh [node]     # give up and restore the healthy state
```

`inject.sh` refuses to start while the namespace `break-fix-app` exists. After a manual
fix and `scripts/random.sh check`, run `scripts/random.sh reset` (or `./reset.sh`) to
remove it. `reset.sh` deletes the namespace only if this scenario created it.

`verify.sh` starts two short-lived test pods in `default` (one on the target node, one on
another worker) and checks traffic between them in both directions, and that `client`
reaches `http://web`. It needs the `busybox:1.36` image, pulled from Docker Hub on first
use.
