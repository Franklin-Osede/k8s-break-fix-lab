# 19. Deploy the same application two ways

Use the [shared setup](README.md) with lab 19 and Helm 3 or 4. Run both exercises from practice. The local [chart](chart/Chart.yaml) and [base](base/kustomization.yaml) require no external chart repository.

## A. Helm, 7 minutes

Inspect the chart defaults. Render release blue locally with two replicas. Install it in the exercise namespace with those values. Upgrade to three replicas, wait for availability, then roll back to the first revision. Do not edit the chart.

<details><summary>Check A</summary>

```bash
helm history blue -n "$NS"
helm get manifest blue -n "$NS" --revision 2 | grep replicas
helm get values blue -n "$NS"
kubectl -n "$NS" rollout status deployment/blue --timeout=120s
kubectl -n "$NS" get deployment blue
```

Expect three revisions including a rollback, three replicas in the manifest of revision 2, a deployed release, and two Ready replicas. Nothing here shows whether you waited for the three to be available: you have to know that. Uninstall blue with Helm after checking.

</details>

## B. Kustomize, 7 minutes

Prepare a temporary copy outside the repository before starting the timer.

```bash
exercise=$(mktemp -d)
cp -R base "$exercise/base"
mkdir "$exercise/overlay"
```

Create an overlay referring to ../base. Use the prefix green-, set three replicas, and add the annotation training=cka19 to the Deployment. Render it, inspect the diff and apply it in the exercise namespace. Leave the base unchanged.

<details><summary>Check B</summary>

```bash
diff -r base "$exercise/base"
kubectl kustomize "$exercise/overlay"
kubectl -n "$NS" rollout status deployment/green-web --timeout=120s
kubectl -n "$NS" get deployment green-web -o jsonpath='{.metadata.annotations.training}{" "}{.status.readyReplicas}{"\n"}'
```

Expect an empty base diff and cka19 3. Remove the overlay resources using kubectl delete -k with the same namespace. Follow shared cleanup.

</details>

Next attempt: change the image in each exercise without modifying either source.
