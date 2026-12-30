# 21b. Install, configure and use an operator with Helm

**15 minutes.** Use the [shared setup](README.md) with lab 21b. You need Helm, cert-manager and access to quay.io. No CRD named bundles.trust.cert-manager.io may exist yet.

Preparation, before the timer:

```bash
kubectl get crd bundles.trust.cert-manager.io
kubectl get namespaces -l trust=company
kubectl -n "$NS" create -f setup/21b.yaml
kubectl create namespace "$NS-app" &&
  kubectl label namespace "$NS-app" trust=company
```

The first command must find nothing, and no namespace may have the label yet. If the app namespace already exists, stop: it is not yours.

The operator trust-manager copies certificates to the namespaces that need them. Its chart is oci://quay.io/jetstack/charts/trust-manager.

1. Install version v0.26.0 as release trust-manager in namespace cka-21b. Configure it so that it trusts namespace cka-21b, does not include the package of public certificates, and removes its CRD when it is uninstalled. The values of the chart tell you how.
2. Upgrade the release to two replicas. Keep the rest of your configuration.
3. Create a Bundle named company. It publishes key ca.crt of ConfigMap company-ca, under key root.pem, only in namespaces labelled trust=company.

<details><summary>Check after the timer</summary>

```bash
helm -n "$NS" history trust-manager
helm -n "$NS" get values trust-manager
kubectl -n "$NS" get pods
kubectl get bundle company -o yaml
kubectl -n "$NS-app" get configmap company -o jsonpath='{.data.root\.pem}' | openssl x509 -noout -subject
kubectl get configmaps -A --field-selector metadata.name=company
```

Expect two revisions, two Ready pods, the subject of the practice CA, and one ConfigMap only. An upgrade without the earlier values silently returns to the defaults of the chart.

Then watch the operator reconcile. The ConfigMap comes back. Stop the watch with Ctrl+C:

```bash
kubectl -n "$NS-app" delete configmap company
kubectl -n "$NS-app" get configmaps --field-selector metadata.name=company -w
```

</details>

Cleanup, before the namespace. Confirm that you created all of this:

```bash
kubectl delete bundle company
helm -n "$NS" uninstall trust-manager
kubectl delete namespace "$NS-app"
```

Next attempt: keep the configuration in a values file, and render the chart before installing it.
