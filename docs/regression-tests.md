# What the regression tests protect

Spoilers: this page names the cause of every break-fix scenario. Practise first.

The cases are in `tests/cases/`; how to run them is in the [README](../README.md#regression-tests-scenario-authors).

## In every scenario it applies to

| Protection | Scenarios |
| --- | --- |
| `inject.sh` goes active only on evidence of exactly its own break; an API error, a partial answer or a refusal by 127.0.0.1 is no evidence | all |
| A successful answer counts only if its command also exits 0. An expected failure (a refusal, a timeout) counts only with its specific message and a failed command. For `nslookup`, only the printed address counts: busybox can exit non-zero after resolving | all with a traffic or API check |
| A change somebody makes meanwhile is kept: patches test the value they read, and a rejected patch stops the script | coredns-broken, service-\*, readiness-probe-failing, kube-proxy-broken, kube-scheduler-misconfig |
| The shared namespace is deleted only if its UID is the one recorded at creation. If that record is missing, unreadable or different, reset deletes nothing and prints the command to do it by hand | the six client/web scenarios, kube-scheduler-misconfig |
| `verify.sh` says recovered only in the namespace with the recorded UID, checked before and after looking | the six client/web scenarios except cni-cross-node, kube-scheduler-misconfig |
| `inject.sh` changes only the `web` object it created, by its UID | service-\*, readiness-probe-failing, kube-scheduler-misconfig |
| An interrupted inject or reset is finished by the next reset | kubelet-misconfig, kube-apiserver-misconfig, kube-scheduler-misconfig, the six client/web scenarios |
| A failed lookup is an error, never "nothing there", and keeps the records | all |
| The state says recovered only after the cleanup; if the check fails, the namespace stays | the six client/web scenarios, kube-scheduler-misconfig |
| `verify.sh` takes the lab lock, so an old check never marks a new injection as recovered | all |

## In one scenario

| Scenario | Protection |
| --- | --- |
| kubelet-down, kubelet-misconfig, containerd-down | `inject.sh` takes only `False` or `Unknown`, read without errors, as NotReady; an ssh failure is never "the service is stopped" |
| kubelet-down, containerd-down | `reset.sh` starts the service only while the injection is pending |
| containerd-down, cni-cross-node, readiness-probe-failing, kube-scheduler-misconfig | Test pods are recorded: those left by a failed cleanup are deleted later, other pods never |
| kubelet-misconfig, containerd-down | The drill accepts only journal lines written after the injection |
| kubelet-misconfig | An edit made during inject or reset is kept; a manual fix clears the records; the kubelet is restarted after an interrupted reset |
| kubelet-misconfig, kube-apiserver-misconfig | Slow answers from a healthy cluster are not reported as not fixed |
| kube-apiserver-misconfig | Works with the API server down: the cluster is identified offline by its CA fingerprint; a manifest fixed by hand, or edited during inject or reset, is kept |
| cni-cross-node | Only the firewall rule with this injection's unique comment is removed; `client` must reach `http://web`, not only traffic between nodes work |
| coredns-broken | `inject.sh` waits for the crash and replaces only pods of the CoreDNS Deployment; the resolved address must be the ClusterIP; other valid changes to the Corefile are kept |
| service-wrong-targetport | A `targetPort` given by name is a valid fix, and so is a number that works when the container declares no ports; a selector that only the running pod matches is not |
| readiness-probe-failing | Removing the probe is not a fix; another valid path is; a new pod made from the template must become Ready too |
| kube-proxy-broken | The affinity is removed only with the recorded mark and an unchanged spec; every node needs kube-proxy |
| kube-scheduler-misconfig | Only a new pod that gets a node counts as fixed; a manifest fixed by hand, or edited during the reset, is kept; the manifest is restored even if the namespace cannot be read; `reset.sh` needs a working scheduler, not a ready `web` |
| service-no-endpoints, service-wrong-targetport, readiness-probe-failing | After a failed check, the namespace is deleted only with `K8S_BREAK_FIX_ABANDON=1` and the recorded UID |

## In the tools

Another cluster with the same context name is refused; `selftest.sh` names
the right node and skips its emergency reset when inject changed nothing;
`selftest-local.sh` stops at the first failure, never copies an old report and refuses to
start if a VM's clock is off; the runner fails when no case runs. The suite never uses the real
`sudo` or host name; a script keeps working on the cluster it checked when the context
changes; `verify.sh` and `reset.sh` of the worker scenarios act on the injected node and
refuse another; blind mode never prints the scenario; `sync.sh` deletes only its own
backups; a restore of the VMs that fails halfway leaves them stopped.

## Right and wrong solutions

`tests/cases/verifiers_accept_right_and_reject_wrong.sh` checks that each `verify.sh`
accepts the repaired state and rejects two different wrong ones. It uses the fake cluster.
On the real cluster the self-test covers one correct repair and the untouched break.

## Known limits

Left as they are, because they need a second person changing the same objects at that moment,
or an unusual setup, on a cluster that is disposable:

- The labels of a test pod left by a failed cleanup decide what the next check deletes, so a
  copy made with those labels would go too.
- If the namespace is replaced in the middle of a reset of Labs 6, 8 or 9, the reset could
  patch the new object before it notices.
- Labs 9 and 11 compare replica counts, not the revision of each pod. Both also start a pod
  of their own.
- Lab 6 refuses a selector with `pod-template-hash`. It works until the next rollout.
