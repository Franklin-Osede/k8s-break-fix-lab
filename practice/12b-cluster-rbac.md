# 12b. Read nodes across the cluster

**8 minutes.** Use the [shared setup](README.md) with lab 12b. You need permission to create cluster roles and to impersonate service accounts.

Preparation, before the timer. Nothing named node-viewer or audit-nodes may exist yet.

```bash
kubectl get clusterrole/node-viewer clusterrolebinding/audit-nodes
mkdir ~/"$NS"
```

If the folder already exists, stop and move it away first: it may hold other notes of yours.

1. Create a ServiceAccount named auditor.
2. Create a ClusterRole named node-viewer that allows only get and list on nodes.
3. Bind it to that account only, for the whole cluster, with a ClusterRoleBinding named audit-nodes.
4. Impersonate the account and find out how the API server identifies it. Write its full user name to ~/cka-12b/identity.txt.

Grant nothing else.

<details><summary>Check after the timer</summary>

```bash
who="system:serviceaccount:$NS:auditor"
kubectl get clusterrole/node-viewer clusterrolebinding/audit-nodes -o yaml
kubectl -n "$NS" get serviceaccount auditor
kubectl auth whoami --as="$who"
grep -Fx "$who" ~/"$NS"/identity.txt
kubectl auth can-i get nodes --as="$who"
kubectl auth can-i list nodes --as="$who"
kubectl auth can-i delete nodes --as="$who"
kubectl auth can-i list pods -A --as="$who"
```

The account exists, and grep prints the line of your file: it is the user name the API server reports. Expect two yes followed by two no answers. Nodes have no namespace, so a RoleBinding would not grant them even if it refers to a ClusterRole.

</details>

Cleanup also needs the two cluster-wide objects. Confirm that you created them, then:

```bash
kubectl delete clusterrolebinding/audit-nodes clusterrole/node-viewer
```

The folder ~/cka-12b stays, with your answers. The next attempt needs a new one, so save what you want to keep. If you made the folder for this lab, delete it:

```bash
rm -r ~/"${NS:?}"
```

Next attempt: reuse one ClusterRole in two namespaces through two RoleBindings.
