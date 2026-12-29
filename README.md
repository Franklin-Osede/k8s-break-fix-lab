# k8s-break-fix-lab

A small, reproducible break-and-fix lab for practising Kubernetes troubleshooting on a
disposable local kubeadm cluster. A script breaks something, you diagnose and fix it with
the usual tools (`kubectl`, `ssh`, `systemctl`, `journalctl`, ...), and another script
checks your fix.

I built it for CKA preparation. It grows only with scenarios that come out of my own
practice.

> **Warning:** this lab deliberately breaks clusters. Use it **only** on disposable local
> training clusters. Never point it at a shared, staging or production cluster.

Labs 1–11 have real cluster results below. [Labs 12–27](practice/README.md) are timed
CKA tasks to do by hand; each one was solved and graded on a real cluster.
[CKA coverage](docs/cka-coverage.md) maps every exam objective to its labs. Start with
[Lab 12, RBAC](practice/12-rbac.md).

## Prerequisites

- A kubeadm cluster with at least one worker node that you can reach by `ssh <node-name>`
  from where you run the scripts, with passwordless `sudo` on that node.
- `kubectl` configured for that cluster, and `bash`.
- Developed on 3 Ubuntu VMs (1 control plane, 2 workers) created with
  [multipass](https://multipass.run/) on Apple Silicon.

Cluster creation is intentionally manual for now: installing a cluster with kubeadm is an
exam skill worth practising by hand. Automation may come later.

## Lab VMs

[setup/vms.sh](setup/vms.sh) manages three plain Ubuntu 24.04 multipass VMs
(`controlplane`, `node01`, `node02`). It sets up `/etc/hosts`, passwordless `ssh` from
`controlplane` to the workers and disables swap. It installs **no** Kubernetes components.

```bash
setup/vms.sh create            # sizes overridable: CP_MEM=4G WORKER_MEM=3G ...
# install Kubernetes by hand on the VMs with kubeadm, following kubernetes.io
setup/vms.sh snapshot clean    # save the healthy cluster
# run scenarios (from controlplane, where kubectl and ssh to the workers work)
setup/vms.sh restore clean     # back to the healthy cluster at any time
setup/vms.sh status            # VMs and their snapshots
setup/vms.sh destroy           # delete and purge the 3 VMs (asks for confirmation)
```

## Safety switches

Every injection goes through the checks in [scripts/lib.sh](scripts/lib.sh):

| Check | Behaviour |
| --- | --- |
| `K8S_BREAK_FIX_LAB=1` | Must be set, or nothing is broken. |
| `LAB_CONTEXT` | The current kubeconfig context must equal it. Default: `kubernetes-admin@kubernetes`. |
| Control-plane guard | Node scenarios refuse nodes with a control-plane/master role label or a kube-apiserver pod. Control-plane scenarios (see below) are the only ones that touch the control plane, and only in a lab with a single control-plane node. |
| One at a time | A new injection is refused while a previous one is still `injecting`, `active` or `failed`. |
| Cluster identity | Besides the context name, the UID of the `kube-system` namespace is checked. The first run registers it in `~/.k8s-break-fix/cluster-uid`; any other cluster is refused, even with the same context name. |
| Ownership | Scripts only change or delete what they created: namespaces are created exclusively and labelled with their scenario, probe pods get unique names and a per-run label, and config files are restored only if they still match what was injected. |
| Lab lock | `inject`, `reset` and `selftest` take an exclusive `flock` on `~/.k8s-break-fix/lock`, so two lab operations never run at the same time. |

State is kept in `~/.k8s-break-fix/state` (mode 600): scenario, target node, timestamp and
status (`injecting`, `active`, `failed`, `recovered`). It is written **before** anything is
broken, so an interrupted injection (for example a dropped ssh session) is still recorded
and can be reset.

```bash
export K8S_BREAK_FIX_LAB=1
export LAB_CONTEXT=kubernetes-admin@kubernetes   # only if yours differs
```

## Usage

### Blind mode

```bash
scripts/random.sh [node]     # inject a random scenario (default node: node01), name not shown
scripts/random.sh check      # run the scenario's verify.sh; marks it recovered on success
scripts/random.sh reveal     # show the recorded scenario and status
scripts/random.sh reset      # restore the healthy state
```

Several scenarios share an opening symptom (a worker `NotReady`, or `client` cannot
reach `http://web`), so the symptom alone does not tell you which one is active.

### A specific scenario

```bash
scenarios/kubelet-down/inject.sh [node]
scenarios/kubelet-down/verify.sh [node]   # exit 0 fixed, 1 not fixed, 2 error
scenarios/kubelet-down/reset.sh [node]
```

`verify.sh` waits up to `VERIFY_TIMEOUT` seconds for the fix to take effect. The default
depends on the scenario, from 60 to 180 seconds:

| Scenario | Default `VERIFY_TIMEOUT` |
| --- | --- |
| kubelet-down, service-no-endpoints, service-wrong-targetport | 60 s |
| kubelet-misconfig, readiness-probe-failing | 90 s |
| containerd-down, cni-cross-node, coredns-broken, kube-proxy-broken, kube-scheduler-misconfig | 120 s (cni-cross-node also waits up to `VERIFY_POD_TIMEOUT`=180 s for its test pods) |
| kube-apiserver-misconfig | 180 s |

`verify.sh --once` (scenarios with a self-test) observes once and answers at once.

### Sync from the Mac

[scripts/sync.sh](scripts/sync.sh) copies the repository into the control-plane VM
reproducibly: only files tracked by git, unpacked into a fresh folder, validated
(`bash -n`, required files), and only then swapped in. The previous copy is kept as
`~/k8s-break-fix-lab.prev`. It refuses to run while a lab operation holds the lab lock.

```bash
scripts/sync.sh        # on the Mac, from the repo
```

### Self-test from the Mac

[scripts/selftest-local.sh](scripts/selftest-local.sh) syncs, then runs the self-test of
each scenario in turn and **stops at the first one that does not pass**, so a cluster left
in a bad state never produces misleading results for the next scenario. It fetches the
report of each run by the exact path that run printed, checks that it belongs to that
scenario and run, and saves it atomically to `~/dev/personal/lab-reports/report-<scenario>.md`
(change with `REPORT_DIR`). The report of a failed run is kept too.

```bash
scripts/selftest-local.sh kubelet-down cni-cross-node service-no-endpoints coredns-broken
```

### Self-test (scenario authors)

`scripts/selftest.sh` is an acceptance test for one scenario. Run it on the control plane,
on a healthy cluster. It holds the lab lock for the whole run.

```bash
scripts/selftest.sh cni-cross-node [node]
```

It runs two paths and a final check:

- **Recovery:** inject, opening symptom, `verify.sh --once` (must say not fixed),
  diagnosis, scripted fix, `verify.sh` (must recover), reset, reset again.
- **Abandonment:** inject, `verify.sh --once` (must say not fixed), reset while broken,
  reset again.
- **Clean environment:** no state, workload, rules or probe pods left behind.

The diagnosis and the fix come from the scenario's `drill.sh`: the commands of the
walkthrough, in order, with step IDs (S symptom, D diagnosis, F fix, C clean) and checks
on the evidence each step must show. The report, with every command and its real output,
is written to `~/.k8s-break-fix/runs/<run-id>/report.md`. Exit code: `0` PASS, `1` FAIL,
`2` could not start.

Latest self-test results on the reference cluster (3 multipass VMs, Ubuntu 24.04,
Kubernetes v1.37.2, containerd 2.2.1, Flannel):

| Scenario | Self-test | Run |
| --- | --- | --- |
| kubelet-down | PASS, 14/14 stages, ~1m50s | 2026-12-28, `93269b0` |
| kubelet-misconfig | PASS, 14/14 stages, ~4m | 2026-12-29, `ebe03d7` |
| containerd-down | PASS, 14/14 stages, ~2m | 2026-12-29, `ebe03d7` |
| kube-apiserver-misconfig | PASS, 14/14 stages, ~3m15s | 2026-12-28, `93269b0` |
| cni-cross-node | PASS, 14/14 stages, ~1m40s | 2026-12-28, `93269b0` |
| service-no-endpoints | PASS, 14/14 stages, ~1m15s | 2026-12-29, `ebe03d7` |
| coredns-broken | PASS, 14/14 stages, ~1m30s | 2026-12-28, `93269b0` |
| service-wrong-targetport | PASS, 14/14 stages, ~1m05s | 2026-12-29, `ebe03d7` |
| readiness-probe-failing | PASS, 14/14 stages, ~2m20s | 2026-12-29, `ebe03d7` |
| kube-proxy-broken | PASS, 14/14 stages, ~2m55s | 2026-12-29, `ebe03d7` |
| kube-scheduler-misconfig | PASS, 14/14 stages, ~2m50s | 2026-12-28, `93269b0` |

The six scenarios marked `ebe03d7` changed after `93269b0` and were run again on that
commit. The scripts of the other five did not change, and the only change in the shared
`scripts/lib.sh` is a new function that they do not call.

`drill.sh` contains the solution, so do not read it before practising a scenario. Only
scenarios with a `drill.sh` and `verify.sh --once` can be self-tested; the others are
being added one by one.

### Continuous integration

Every push runs [checks](.github/workflows/checks.yml) on GitHub Actions: Bash syntax,
ShellCheck and the regression suite below. CI never touches a cluster; real failure
injection runs only on the lab cluster with `scripts/selftest-local.sh`.

### Regression tests (scenario authors)

`tests/run.sh` checks the failure handling of the scripts without a cluster: `kubectl` is
replaced by a fake (`tests/mocks/kubectl`) that can simulate an unreachable API, a flaky
namespace lookup, broken DNS or a script killed halfway. Each case in `tests/cases/` runs
with its own `HOME` and state.

```bash
tests/run.sh            # all cases
tests/run.sh coredns    # only cases whose name contains "coredns"
TEST_JOBS=1 tests/run.sh # one at a time (default: 4 at the same time)
```

Every fix to failure handling gets a case, and the case must fail against the old code.
Every scenario must prove that it cannot change or delete resources it did not create.

What the cases protect in every scenario it applies to:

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

What they protect in one scenario:

| Scenario | Protection |
| --- | --- |
| kubelet-down, kubelet-misconfig, containerd-down | `inject.sh` takes only `False` or `Unknown`, read without errors, as NotReady; an ssh failure is never "the service is stopped" |
| kubelet-down, containerd-down | `reset.sh` starts the service only while the injection is pending |
| containerd-down, cni-cross-node | Test pods are recorded: those left by a failed cleanup are deleted later, other pods never |
| kubelet-misconfig, containerd-down | The drill accepts only journal lines written after the injection |
| kubelet-misconfig | A manual fix clears the records; the kubelet is restarted after an interrupted reset |
| kube-apiserver-misconfig | Works with the API server down: the cluster is identified offline by its CA fingerprint; a manifest fixed by hand, or edited during inject or reset, is kept |
| cni-cross-node | Only the firewall rule with this injection's unique comment is removed |
| coredns-broken | `inject.sh` waits for the crash; other valid changes to the Corefile are kept |
| service-wrong-targetport | A `targetPort` given by name is a valid fix |
| readiness-probe-failing | Removing the probe is not a fix; another valid path is |
| kube-proxy-broken | The affinity is removed only with the recorded mark and an unchanged spec; every node needs kube-proxy |
| kube-scheduler-misconfig | Only a new pod that gets a node counts as fixed; a manifest fixed by hand, or edited during the reset, is kept; the manifest is restored even if the namespace cannot be read; `reset.sh` needs a working scheduler, not a ready `web` |

And in the tools: another cluster with the same context name is refused; `selftest.sh` names
the right node and skips its emergency reset when inject changed nothing;
`selftest-local.sh` stops at the first failure, never copies an old report and refuses to
start if a VM's clock is off; the runner fails when no case runs.

### Exam terminal setup

[setup/exam-shell.sh](setup/exam-shell.sh) adds only what you can also type by hand in
the exam terminal: `alias k=kubectl`, completion for `k`, `$do` and `$now`, plus 2-space
indentation in vim. It only appends missing lines and never overwrites existing files.

```bash
bash setup/exam-shell.sh && source ~/.bashrc
```

## Scenarios

| Scenario | Symptom |
| --- | --- |
| [kubelet-down](scenarios/kubelet-down/README.md) | A worker node is `NotReady`. |
| [kubelet-misconfig](scenarios/kubelet-misconfig/README.md) | A worker node is `NotReady`. |
| [containerd-down](scenarios/containerd-down/README.md) | A worker node is `NotReady`. |
| [kube-apiserver-misconfig](scenarios/kube-apiserver-misconfig/README.md) | `kubectl` cannot reach the API server. Control-plane scenario. |
| [cni-cross-node](scenarios/cni-cross-node/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. |
| [service-no-endpoints](scenarios/service-no-endpoints/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. |
| [coredns-broken](scenarios/coredns-broken/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. |
| [service-wrong-targetport](scenarios/service-wrong-targetport/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. |
| [readiness-probe-failing](scenarios/readiness-probe-failing/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. |
| [kube-proxy-broken](scenarios/kube-proxy-broken/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. Changes the `kube-proxy` DaemonSet. |
| [kube-scheduler-misconfig](scenarios/kube-scheduler-misconfig/README.md) | A new pod of `web` in `break-fix-app` stays `Pending`. All nodes are `Ready`. Control-plane scenario. |

## Adding a scenario

Create `scenarios/<name>/` (lowercase letters, digits and dashes) with:

- `README.md`: describes the **symptom only** (what you would observe), never the cause
  or the fix.
- `inject.sh`: breaks the cluster. It must source `scripts/lib.sh`, call
  `require_lab_switch`, `require_lab_context`, `require_no_active_injection` (and
  `require_worker_node` for node scenarios), then `state_write <name> <node> injecting`
  **before** breaking anything, and `active` or `failed` afterwards.
- `verify.sh`: exits `0` when fixed, `1` when not fixed yet, `2` on connection or permission
  errors, and calls `state_mark_recovered` on success. Its output should describe symptoms,
  not the cause.
- `reset.sh`: restores the healthy state. It must be safe to run repeatedly and must not
  change anything the scenario did not change.
- `drill.sh` (needed for `scripts/selftest.sh`): the walkthrough as phases `symptom`,
  `diagnose`, `fix` and `clean`, using the helpers in `scripts/test/drill-lib.sh`. Its
  `verify.sh` must also accept `--once` (observe once, do not wait for recovery).
- A regression case in `tests/cases/` for any failure handling the scenario adds (state
  records, restore logic, ownership checks).
- `target` (optional): a file containing `control-plane` for scenarios that break the
  control plane. Those call `require_control_plane_node` instead of `require_worker_node`,
  are run on the control-plane node, and get no node argument from `scripts/random.sh`.

Conventions: `set -euo pipefail`, comments, an optional target node argument (default
`node01`), node-level actions over `ssh`. Make the scripts executable; `random.sh` picks up
any folder with an executable `inject.sh`.

## Author

Built by Franklin Osede, platform and DevOps engineer.
[LinkedIn](https://www.linkedin.com/in/franklinosede/) ·
[GitHub](https://github.com/Franklin-Osede)

## License

[MIT](LICENSE)
