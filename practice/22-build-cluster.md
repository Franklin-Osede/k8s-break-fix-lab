# 22. Build a cluster by hand with kubeadm

**45 minutes.** This lab does not use the shared setup: it needs two empty Ubuntu 24.04 machines, lab22-cp and lab22-node01, that can reach each other by name and use swap. The Calico v3.33.1 manifests, for the installation with the Tigera operator, are in ~/calico on lab22-cp, in the order in which they are applied.

Use the kubernetes.io documentation, as in the exam. Work on each machine with sudo.

1. Prepare both machines. No swap, now or after a reboot. IPv4 forwarding on, now and after a reboot. Containerd installed, running, and using the systemd cgroup driver.
2. Install kubeadm, kubelet and kubectl v1.37 on both, from the Kubernetes repository. Hold the packages.
3. Create the control plane on lab22-cp with pod network 10.247.0.0/16. Make kubectl work for your user there.
4. Install Calico with that same pod network. The downloaded file uses another one.
5. Join lab22-node01 as a worker.
6. Create a Deployment named hello with image nginx:1.27-alpine and two replicas.

<details><summary>Check after the timer</summary>

On each machine:

```bash
swapon --show; grep swap /etc/fstab
sysctl net.ipv4.ip_forward; grep -rs ip_forward /etc/sysctl.d
systemctl is-active containerd; systemctl is-enabled containerd
sudo containerd config dump | grep SystemdCgroup
kubeadm version -o short; apt-mark showhold
```

On lab22-cp:

```bash
kubectl get nodes -o wide
kubectl get tigerastatus
kubectl get pods -A -o wide
kubectl -n kube-system get configmap kubeadm-config -o yaml | grep podSubnet
```

Both nodes are Ready, every status is Available, and the pods of hello have addresses that start with 10.247. A node that stays NotReady usually has no working pod network: read the kubelet log and the pods of calico-system before starting again.

</details>

Next attempt: delete the machines and repeat it. Then try to join a second worker with a token that you create yourself.
