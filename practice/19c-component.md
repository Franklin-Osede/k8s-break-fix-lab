# 19c. Install a cluster component with Kustomize

**10 minutes.** Use the [shared setup](README.md) with lab 19c. You need permission to create cluster roles. Directory component holds the manifests of kube-state-metrics, which turns the state of cluster objects into metrics.

Preparation, before the timer:

```bash
kubectl get clusterrole,clusterrolebinding | grep kube-state-metrics
mkdir ~/"$NS" && cp -R component ~/"$NS"/
```

The first command must print nothing. If the folder already exists, stop and move it away first: it may hold other files of yours. If a cluster role or binding with that name exists, stop: installing would change it, and the cleanup would delete it. Without editing the files in ~/cka-19c/component, write an overlay in ~/cka-19c/overlay and install the component with it, so that:

1. Every object that has a namespace is in cka-19c, and every name starts with lab-. The cluster role and its binding have no namespace, but the binding must point to the account in cka-19c.
2. Every object has the label team=platform. The selectors stay as they are.
3. It runs two replicas.
4. It only watches nodes and pods. Its container takes the argument --resources with a list separated by commas.

Look at the result before you apply it.

<details><summary>Check after the timer</summary>

```bash
diff -r component ~/"$NS"/component
kubectl kustomize ~/"$NS"/overlay | grep -E '^kind|^  name|namespace|team'
kubectl -n "$NS" rollout status deployment/lab-kube-state-metrics --timeout=120s
kubectl -n "$NS" get deployment lab-kube-state-metrics -o jsonpath='{.status.readyReplicas}{"\n"}{.spec.template.spec.containers[0].args}{"\n"}{.spec.selector}{"\n"}'
kubectl get clusterrolebinding lab-kube-state-metrics -o yaml
ip=$(kubectl -n "$NS" get pods -o jsonpath='{.items[0].status.podIP}')
curl -sS -m 5 "http://$ip:8080/metrics" | grep '^# TYPE' | cut -d_ -f2 | sort | uniq -c
```

The base has no differences. Two replicas are ready, the arguments limit the resources, and the selector has no team label. The binding points to the account in cka-19c, not in kube-system. The last command counts the metrics per kind of object: node and pod only. If one is missing, read the pod log for permission errors.

</details>

Cleanup first, because it also has cluster-wide objects:

```bash
kubectl delete -k ~/"$NS"/overlay
```

The folder ~/cka-19c stays, with your answers. The next attempt needs a new one, so save what you want to keep. If you made the folder for this lab, delete it:

```bash
rm -r ~/"${NS:?}"
```

Next attempt: change the image tag with the images field, and render without applying.
