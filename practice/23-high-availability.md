# 23. Build a highly available control plane

**45 minutes.** This lab does not use the shared setup. It needs four Ubuntu 24.04 machines that can reach each other by name: lab23-lb with HAProxy installed, and lab23-cp1, lab23-cp2 and lab23-cp3 with containerd and the packages of Kubernetes v1.37 ready for kubeadm. The Calico manifests are in ~/calico on lab23-cp1.

Use the kubernetes.io documentation on high availability with kubeadm.

1. Configure HAProxy on lab23-lb: it receives TCP 6443 and sends it to the API servers of the three control planes. It checks their health.
2. Create the cluster on lab23-cp1. Its address is lab23-lb:6443 and its pod network is 10.248.0.0/16. Make kubectl work for your user there.
3. Install Calico with that same pod network.
4. Join lab23-cp2 and lab23-cp3 as control planes, with etcd on the same machines.
5. Test a failure. Stop machine lab23-cp1 and wait until its node is NotReady. From lab23-cp2, create a ConfigMap named survived in namespace default. Then start lab23-cp1 again.

<details><summary>Check after the timer</summary>

```bash
curl -k https://lab23-lb:6443/readyz
kubectl get nodes
kubectl -n kube-system get pods -l tier=control-plane -o wide
kubectl -n kube-system get configmap kubeadm-config -o yaml | grep controlPlaneEndpoint
kubectl -n kube-system exec etcd-lab23-cp1 -- etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/healthcheck-client.crt \
  --key=/etc/kubernetes/pki/etcd/healthcheck-client.key endpoint health --cluster
kubectl get configmap survived -o jsonpath='{.metadata.creationTimestamp}{"\n"}'
kubectl get node lab23-cp1 -o jsonpath='{.status.conditions[?(@.type=="Ready")].lastTransitionTime}{"\n"}'
```

Expect ok from the load balancer, three Ready control planes with four components each, and three healthy etcd members. With three members etcd tolerates the loss of one: two still agree. With two lost, the API stops accepting writes.

The ConfigMap must be older than the last change of lab23-cp1 to Ready: it was written before the machine came back. These times do not show that the node was already NotReady when you wrote it, so watch for that during step 5.

The load balancer is now the only single point of failure. Stop HAProxy and see what kubectl answers. Then start it again, and go on only when readyz answers ok through it.

</details>

Next attempt: stop two control planes and explain what still works. Then recover without rebuilding.
