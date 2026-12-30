# 25. Read logs, metrics and a container that keeps dying

**15 minutes.** Use the [shared setup](README.md) with lab 25. Confirm kubectl top nodes returns metrics. Do not read the preparation file: it gives the answers away.

Preparation, before the timer. Wait about a minute afterwards.

```bash
kubectl -n "$NS" create -f setup/25.yaml
mkdir ~/"$NS"
```

If the folder already exists, stop and move it away first: it may hold other notes of yours.

Write each answer as one line in the file named, inside ~/cka-25.

1. Container sync of pod report logged one error. Write that line to error.txt.
2. Pod importer failed the first time it ran and is working now. Write the line that explains the failure to reason.txt.
3. Write the name of the pod labelled role=worker that uses the most CPU to top-cpu.txt.
4. The pod of Deployment cruncher keeps restarting. Write the termination reason that Kubernetes reports to cruncher.txt. Do it before the repair: the new pod does not have it.
5. Repair cruncher by raising its memory limit to 128Mi. Change nothing else in it.

<details><summary>Check after the timer</summary>

```bash
head ~/"$NS"/*.txt
kubectl -n "$NS" logs report -c sync | grep ERROR
kubectl -n "$NS" logs importer --previous
kubectl -n "$NS" top pods -l role=worker --sort-by=cpu
kubectl -n "$NS" get pods -l app=cruncher
kubectl -n "$NS" get deployment cruncher -o jsonpath='{.spec.template.spec.containers[0].resources}{"\n"}'
```

The files error.txt and reason.txt hold exactly the line that the matching command shows, and top-cpu.txt only the pod name of the first row. No command shows the answer of cruncher.txt after the repair: it was in the last state of the old container. Container api of pod report also logs an error: that is not the one asked for. The new cruncher pod stays Running with 0 restarts, a 128Mi limit and its original 16Mi request. A state such as CrashLoopBackOff is not a termination reason.

</details>

The folder ~/cka-25 stays, with your answers. The next attempt needs a new one, so save what you want to keep. If you made the folder for this lab, delete it:

```bash
rm -r ~/"${NS:?}"
```

Next attempt: answer the same questions with kubectl describe and events only, and note what they cannot tell you.
