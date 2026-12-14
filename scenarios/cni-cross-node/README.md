# cni-cross-node

## Symptom

After injection, the pod `client` in the namespace `break-fix-cni` cannot reach the
Service `web` in the same namespace. Every node is `Ready` and every pod is `Running`.

The two pods run on different worker nodes: `client` on the target node (default
`node01`), `web` on another worker.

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

`verify.sh` starts two short-lived test pods in `default` (one on the target node, one on
another worker) and checks traffic between them in both directions. It needs the
`busybox:1.36` image, pulled from Docker Hub on first use.
