# 17. Configure a workload and autoscale it

**12 minutes.** Use the [shared setup](README.md) with lab 17. Confirm kubectl top nodes returns metrics. Use only a dummy secret.

Create ConfigMap settings with MODE=practice and Secret credentials with a nonempty key named token. Create Deployment api using nginx:1.27-alpine. Load MODE from settings as an environment variable, mount credentials read-only at /run/credentials and set the container CPU request to 100m. Create an autoscaling/v2 HPA named api targeting 60 percent average CPU utilization, minimum two and maximum five replicas.

<details><summary>Check after the timer</summary>

```bash
kubectl -n "$NS" rollout status deployment/api --timeout=120s
kubectl -n "$NS" get deployment api -o yaml
kubectl -n "$NS" exec deployment/api -- sh -c 'test "$MODE" = practice && test -s /run/credentials/token && echo configured'
kubectl -n "$NS" get hpa api -o yaml
kubectl -n "$NS" describe hpa api
```

Expect configured, a ConfigMap reference, a read-only Secret mount and two or more Ready replicas. Wait for a numeric CPU measurement and ScalingActive=True. An unknown metric is incomplete. Do not print the token.

</details>

Next attempt: change MODE and demonstrate when running containers observe the change.
