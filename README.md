# k8s-break-fix-lab

A small, reproducible break-and-fix lab for practising Kubernetes troubleshooting on a
disposable local kubeadm cluster. A script breaks something, you diagnose and fix it with
the usual tools (`kubectl`, `ssh`, `systemctl`, `journalctl`, ...), and another script
checks your fix.

I built it for CKA preparation: break-fix scenarios for troubleshooting, and timed tasks for
the other exam objectives.

> **Warning:** this lab deliberately breaks clusters. Use it **only** on disposable local
> training clusters. Never point it at a shared, staging or production cluster.

**Status:** all 27 labs are built and were tested on real clusters, most recently on
2026-12-30. Labs 1–11 are break-fix scenarios; their results are [below](#self-test-scenario-authors).
[Labs 12–27](practice/README.md) are timed CKA tasks to do by hand; each one was solved and
graded on a real cluster. What is PENDING is my own practice of them, by hand and against the
clock.
[CKA coverage](docs/cka-coverage.md) maps every exam objective to its labs. Start with
[Lab 12, RBAC](practice/12-rbac.md).

## Prerequisites

- A disposable kubeadm cluster on Linux with one control-plane node and **two** schedulable
  workers. Labs 5 to 10 put pods on two different workers and refuse to start with one.
- Flannel with the VXLAN backend (Lab 5 needs it), kube-proxy in iptables mode, containerd,
  IPv4 and the cluster domain `cluster.local`.
- Run the scripts on the control plane, with `kubectl` configured for that cluster,
  `ssh <node-name>` to every worker and passwordless `sudo` on every node. Each node's
  name is its hostname.
- `bash`, `python3` and `flock` there. The Mac only needs multipass and git.
- `crictl` on every node, working with `sudo`. The kubeadm packages normally install it.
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
| Pinned kubeconfig | Each run works on a private copy of the current context, so switching context in another terminal cannot redirect it to another cluster. |
| Ownership | Scripts only change or delete what they created: namespaces are created exclusively and recognised by their recorded UID, probe pods get unique names and a per-run label, and config files are restored only if they still match what was injected. |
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
scripts/random.sh check      # is it fixed? says only yes, no or could not check
scripts/random.sh reset      # clean up: after a successful check, or to give up. It names the scenario
scripts/random.sh reveal     # show the recorded scenario and status
```

Always finish with `reset`, also after a successful `check`: it removes the workload and the
records of the scenario. The next injection is refused until then. `check` keeps the
details, which would give the scenario away, in `~/.k8s-break-fix/last-check.log`.

Several scenarios share an opening symptom (a worker `NotReady`, or `client` cannot
reach `http://web`), so the symptom alone does not tell you which one is active.

Your task is the same in all of them. Start with `kubectl get nodes`, then look at the
namespace `break-fix-app`, if it exists. You are done when `kubectl` works, every node is
`Ready`, `kubectl logs` and `kubectl exec` work for pods on every node, every replica of `web`
is ready and, if there is a pod `client`, `http://web` answers from it. Aim for 10 minutes,
counted from the end of the injection.

Repair the cause. The repair must hold for pods created later, on every node and for the whole
cluster. Do not get around it: no pods placed by hand, no fixed addresses, no health checks
removed, no namespace deleted, no node joined again, no `kubeadm init` and no snapshot restored.
`check` can say no while the page already answers, if the repair would not last.

After `reset`, compare your path with the functions `diagnose` and `fix` of that scenario's
`drill.sh`.

If you restart the kubelet while the API server is down, restart it once more after your
repair: it can miss changes made in between.

### A specific scenario

```bash
scenarios/kubelet-down/inject.sh [node]
scenarios/kubelet-down/verify.sh [node]   # exit 0 fixed, 1 not fixed, 2 error
scenarios/kubelet-down/reset.sh [node]
```

Without a node, `verify.sh` and `reset.sh` use the node that scenario broke last. Run
`reset.sh` at the end, also after a successful `verify.sh`.

`reset.sh` never overwrites a change it does not recognise. In the scenarios where
everything happens inside the namespace `break-fix-app` (6, 8 and 9), a different wrong
edit therefore keeps the namespace. The exception is a missing Deployment, Service or
`client` pod: then there is nothing left to check, and the reset deletes the namespace. To
give up and discard your changes in it:

```bash
K8S_BREAK_FIX_ABANDON=1 scripts/random.sh reset   # or the scenario's reset.sh
```

In the scenarios that change a file or the configuration of a component (2, 4, 7 and 11),
`reset.sh` also leaves an edit of yours that does not work, and says so. The original was saved
before the break. The page of the scenario has the command that puts it back, folded because it
names the file; in blind mode, `scripts/random.sh reveal` says which page. Then run `reset` again.

`verify.sh` waits up to `VERIFY_TIMEOUT` seconds for the fix to take effect. The default
depends on the scenario, from 60 to 180 seconds:

| Scenario | Default `VERIFY_TIMEOUT` |
| --- | --- |
| kubelet-down, service-no-endpoints, service-wrong-targetport | 60 s (service-wrong-targetport also waits up to `VERIFY_POD_TIMEOUT`=60 s if it needs a test pod) |
| kubelet-misconfig, readiness-probe-failing | 90 s (readiness-probe-failing also waits up to `VERIFY_POD_TIMEOUT`=60 s for its test pod) |
| containerd-down, cni-cross-node, coredns-broken, kube-proxy-broken, kube-scheduler-misconfig | 120 s (cni-cross-node also waits up to `VERIFY_POD_TIMEOUT`=180 s for its test pods) |
| kube-apiserver-misconfig | 180 s |

`verify.sh --once` (used by the self-test) does not wait for a fix to take effect. It answers
at once while the scenario is broken. On a repaired cluster it can still take a few seconds
for a second reading (kubelet-misconfig), or as long as its test pods need to start
(containerd-down, cni-cross-node, readiness-probe-failing, kube-scheduler-misconfig, and
service-wrong-targetport if the container does not declare the port).

### Sync from the Mac

[scripts/sync.sh](scripts/sync.sh) copies the repository into the control-plane VM
reproducibly: only files tracked by git, unpacked into a fresh folder, validated
(`bash -n`, required files), and only then swapped in. The previous copy is kept as
`~/k8s-break-fix-lab.prev`; a directory of that name that the script did not make is never
deleted. It refuses to run while a lab operation holds the lab lock.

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
| kubelet-down | PASS, 14/14 stages, ~2m | 2026-12-30, `8f1384d` |
| kubelet-misconfig | PASS, 14/14 stages, ~3m45s | 2026-12-30, corrected scripts |
| containerd-down | PASS, 14/14 stages, ~1m45s | 2026-12-30, `8f1384d` |
| kube-apiserver-misconfig | PASS, 14/14 stages, ~3m20s | 2026-12-30, `8f1384d` |
| cni-cross-node | PASS, 14/14 stages, ~2m35s | 2026-12-30, `8f1384d` |
| service-no-endpoints | PASS, 14/14 stages, ~1m | 2026-12-30, `8f1384d` |
| coredns-broken | PASS, 14/14 stages, ~1m25s | 2026-12-30, corrected scripts |
| service-wrong-targetport | PASS, 14/14 stages, ~50s | 2026-12-30, `8f1384d` |
| readiness-probe-failing | PASS, 14/14 stages, ~1m20s | 2026-12-30, `8f1384d` |
| kube-proxy-broken | PASS, 14/14 stages, ~1m30s | 2026-12-30, `8f1384d` |
| kube-scheduler-misconfig | PASS, 14/14 stages, ~2m40s | 2026-12-30, `8f1384d` |

"Corrected scripts" means the change that followed a review of the repository: those two
scenarios were fixed, and tested again just before the change was committed.

On the same day, on commit `8f1384d`, I also tried two or three wrong repairs per scenario on
that cluster. `verify.sh` rejected all of them, and accepted the right one. The review then
found one more that it accepted; it is part of that correction. The script of that run is not
in this repository, because it contains the solutions.

`drill.sh` contains the solution, and `inject.sh`, `verify.sh` and `reset.sh` name the cause:
do not read them before practising a scenario.

### Continuous integration

Every push runs [checks](.github/workflows/checks.yml) on GitHub Actions: Bash syntax,
ShellCheck and the regression suite below. CI never touches a cluster; real failure
injection runs only on the lab cluster with `scripts/selftest-local.sh`.

### Regression tests (scenario authors)

`tests/run.sh` checks the scripts without a cluster: `kubectl`, `ssh`, `sudo` and the other
commands that could reach a machine are replaced by fakes (`tests/mocks/`) that can simulate
an unreachable API, a flaky namespace lookup, broken DNS or a script killed halfway. It needs
Linux. Use CI or a separate machine, never a node of the lab cluster. Each
case in `tests/cases/` runs with its own `HOME` and state.

```bash
tests/run.sh            # all cases
tests/run.sh coredns    # only cases whose name contains "coredns"
TEST_JOBS=1 tests/run.sh # one at a time (default: 4 at the same time)
```

Every fix to failure handling gets a case, and the case must fail against the old code.
Every scenario must prove that it cannot change or delete resources it did not create.

What the cases protect, scenario by scenario, is in
[docs/regression-tests.md](docs/regression-tests.md). It names the causes, so read it only
after practising.

### Exam terminal setup

[setup/exam-shell.sh](setup/exam-shell.sh) adds only what you can also type by hand in
the exam terminal: `alias k=kubectl`, completion for `k`, `$do` and `$now`, plus 2-space
indentation in vim. Completion needs the `bash-completion` package. The script only appends
missing lines and never overwrites existing files.

```bash
bash setup/exam-shell.sh && source ~/.bashrc
```

## Scenarios

The targets are my own estimates, counted from the end of the injection. I have not confirmed
them by practising yet.

| Lab | Scenario | Symptom | Target |
| ---: | --- | --- | ---: |
| 1 | [kubelet-down](scenarios/kubelet-down/README.md) | A worker node is `NotReady`. | 5 min |
| 2 | [kubelet-misconfig](scenarios/kubelet-misconfig/README.md) | A worker node is `NotReady`. | 8 min |
| 3 | [containerd-down](scenarios/containerd-down/README.md) | A worker node is `NotReady`. | 5 min |
| 4 | [kube-apiserver-misconfig](scenarios/kube-apiserver-misconfig/README.md) | `kubectl` cannot reach the API server. Control-plane scenario. | 10 min |
| 5 | [cni-cross-node](scenarios/cni-cross-node/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. | 12 min |
| 6 | [service-no-endpoints](scenarios/service-no-endpoints/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. | 8 min |
| 7 | [coredns-broken](scenarios/coredns-broken/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. | 10 min |
| 8 | [service-wrong-targetport](scenarios/service-wrong-targetport/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. | 8 min |
| 9 | [readiness-probe-failing](scenarios/readiness-probe-failing/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. | 8 min |
| 10 | [kube-proxy-broken](scenarios/kube-proxy-broken/README.md) | From `client` in `break-fix-app`, `http://web` does not answer. All nodes are `Ready`. | 10 min |
| 11 | [kube-scheduler-misconfig](scenarios/kube-scheduler-misconfig/README.md) | A new pod of `web` in `break-fix-app` stays `Pending`. All nodes are `Ready`. Control-plane scenario. | 10 min |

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

[MIT](LICENSE), except the kube-state-metrics manifests in `practice/component/`, which are
under the [Apache License 2.0](practice/component/LICENSE).
