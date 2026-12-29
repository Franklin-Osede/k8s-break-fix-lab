# 19c. Install a cluster component with Kustomize

**10 minutes.** Use the [shared setup](README.md) with lab 19c. You need permission to create cluster roles. Directory component holds the manifests of kube-state-metrics, which turns the state of cluster objects into metrics.

Preparation, before the timer:

```bash
kubectl get clusterrole kube-state-metrics lab-kube-state-metrics
mkdir ~/"$NS" && cp -R component ~/"$NS"/
```

Both cluster roles must be missing. Without editing the files in ~/cka-19c/component, write an overlay in ~/cka-19c/overlay and install the component with it, so that:

1. Everything is in namespace cka-19c, and every name starts with lab-.
2. Every object has the label team=platform. The selectors stay as they are.
3. It runs two replicas.
4. It only watches nodes and pods. Its container takes the argument --resources with a list separated by commas.

Look at the result before you apply it.

<details><summary>Check after the timer</summary>

```bash
diff -r component ~/"$NS"/component
kubectl kustomize ~/"$NS"/overlay | grep -E '^kind|^  name|namespace|team'
kubectl -n "$NS" rollout status deployment/lab-kube-state-metrics --timeout=120s
kubectl get clusterrolebinding lab-kube-state-metrics -o yaml
ip=$(kubectl -n "$NS" get pods -o jsonpath='{.items[0].status.podIP}')
curl -sS -m 5 "http://$ip:8080/metrics" | grep -cE '^kube_(node|pod)_info'
```

The base has no differences. The binding points to the account in cka-19c, not in kube-system. The metrics describe your nodes and pods: if they are missing, read the pod log for permission errors.

</details>

Cleanup first, because it also has cluster-wide objects:

```bash
kubectl delete -k ~/"$NS"/overlay
```

Next attempt: change the image tag with the images field, and render without applying.
