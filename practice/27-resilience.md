# 27. Probe a slow application and limit a namespace

**15 minutes.** Use the [shared setup](README.md) with lab 27.

Preparation, before the timer:

```bash
kubectl -n "$NS" create -f setup/27.yaml
```

Container web of Deployment portal listens on port 8080 and takes about 25 seconds to start.

1. Create a LimitRange named defaults. Containers that do not say otherwise get a request of 100m CPU and 64Mi, and a limit of 200m CPU and 128Mi.
2. Create a ResourceQuota named team: at most 5 pods, 1 CPU of requests and 1Gi of memory requests. Set no other limit.
3. Add HTTP probes to portal. A startup probe on /healthz gives it at least 60 seconds. A liveness probe checks /healthz every 10 seconds. A readiness probe checks /ready every 5 seconds.
4. Create a pod named plain with image nginx:1.27-alpine. Do not write any resources in it: they must come from the LimitRange.

Portal must end up available, without a single restart.

<details><summary>Check after the timer</summary>

```bash
kubectl -n "$NS" describe limitrange defaults
kubectl -n "$NS" describe resourcequota team
kubectl -n "$NS" rollout status deployment/portal --timeout=120s
kubectl -n "$NS" get pods
kubectl -n "$NS" describe pod -l app=portal | grep -E 'Liveness|Readiness|Startup'
kubectl -n "$NS" get pod plain -o jsonpath='{.metadata.annotations}{"\n"}{.spec.containers[0].resources}{"\n"}'
```

Multiply the period of the startup probe by its failure threshold: the result is 60 or more. Pod plain has an annotation from the LimitRanger plugin. A pod created before the LimitRange keeps no resources: create it again. If a rollout stalls after the quota exists, read the events of its ReplicaSet.

Then see the repair happen. The liveness probe fails, the container restarts, and the pod recovers:

```bash
kubectl -n "$NS" exec deployment/portal -- rm /www/healthz
kubectl -n "$NS" get pods -w
```

</details>

Next attempt: reach the quota with a Deployment, and find where Kubernetes reports the rejection.
