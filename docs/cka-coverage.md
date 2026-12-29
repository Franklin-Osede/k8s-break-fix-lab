# CKA coverage

Every objective of the CKA curriculum for Kubernetes v1.37, mapped to the labs that practise
it. The objectives are paraphrased. Exact wording and weights:
[Linux Foundation CKA page](https://training.linuxfoundation.org/certification/certified-kubernetes-administrator-cka/)
(checked 2026-12-28; statuses updated 2026-12-29).

An objective is closed only when its last three columns say DONE.

| Column | DONE means |
| --- | --- |
| Labs built | Every lab listed exists and covers its part of the objective |
| Checker | It grades the learner's own work with PASS, FAIL or ERROR, and was tested with a correct solution and at least two wrong ones |
| Real run | The exercise and its checker ran on a real cluster |
| Practised | Done by hand, without hints and inside the time limit |

PARTIAL means that something is still missing for at least one lab of the row.

## Troubleshooting (30%)

| Objective | Labs | Labs built | Checker | Real run | Practised |
| --- | --- | --- | --- | --- | --- |
| Clusters and nodes | 1, 2, 3 | DONE | DONE | PARTIAL | PENDING |
| Cluster components | 4, 7, 10, 11 | DONE | DONE | PARTIAL | PENDING |
| Cluster and application resource usage | 17, 25 | DONE | DONE | DONE | PENDING |
| Container output streams | 1 to 4, 11, 25 | DONE | DONE | PARTIAL | PENDING |
| Services and networking | 5 to 10 | DONE | DONE | PARTIAL | PENDING |

## Cluster architecture, installation and configuration (25%)

| Objective | Labs | Labs built | Checker | Real run | Practised |
| --- | --- | --- | --- | --- | --- |
| Role-based access control | 12, 12b | DONE | DONE | DONE | PENDING |
| Infrastructure for a cluster | 22 | DONE | DONE | DONE | PENDING |
| Create and manage clusters with kubeadm | 20, 22 | DONE | DONE | DONE | PENDING |
| Cluster lifecycle | 20, 22 | DONE | DONE | DONE | PENDING |
| Highly available control plane | 23 | DONE | DONE | DONE | PENDING |
| Helm and Kustomize for cluster components | 19, 19c, 21b | DONE | DONE | DONE | PENDING |
| Extension interfaces: CNI, CSI, CRI | 3, 5, 22, 24 | DONE | DONE | PARTIAL | PENDING |
| CRDs and operators | 21, 21b | DONE | DONE | DONE | PENDING |

## Services and networking (20%)

| Objective | Labs | Labs built | Checker | Real run | Practised |
| --- | --- | --- | --- | --- | --- |
| Connectivity between pods | 5 | DONE | DONE | DONE | PENDING |
| Network policies | 13, 13b | DONE | DONE | DONE | PENDING |
| Service types and endpoints | 6, 8, 10, 26 | DONE | DONE | PARTIAL | PENDING |
| Gateway API | 18 | DONE | DONE | DONE | PENDING |
| Ingress controllers and resources | 18 | DONE | DONE | DONE | PENDING |
| CoreDNS | 7, 13b, 26 | DONE | DONE | DONE | PENDING |

## Workloads and scheduling (15%)

| Objective | Labs | Labs built | Checker | Real run | Practised |
| --- | --- | --- | --- | --- | --- |
| Deployments, rolling updates and rollbacks | 16 | DONE | DONE | DONE | PENDING |
| ConfigMaps and Secrets | 17 | DONE | DONE | DONE | PENDING |
| Workload autoscaling | 17 | DONE | DONE | DONE | PENDING |
| Self-healing workloads | 9, 16, 27 | DONE | DONE | PARTIAL | PENDING |
| Pod admission and scheduling | 15, 27 | DONE | DONE | DONE | PENDING |

## Storage (10%)

| Objective | Labs | Labs built | Checker | Real run | Practised |
| --- | --- | --- | --- | --- | --- |
| Storage classes and dynamic provisioning | 14, 24 | DONE | DONE | DONE | PENDING |
| Volume types, access modes and reclaim policies | 14, 24 | DONE | DONE | DONE | PENDING |
| Persistent volumes and claims | 14, 24 | DONE | DONE | DONE | PENDING |

## What the statuses rest on

- Labs 1 to 11: self-test results on commit `93269b0`, in the [README](../README.md).
  The scripts of Labs 2, 3, 6, 8, 9 and 10 changed afterwards and need a new run on the
  cluster. Until then, the real run of their rows stays PARTIAL.
- Labs 12 to 27: on 2026-12-28 and 2026-12-29 each one was solved on a real cluster, and
  its checker passed a correct solution and rejected at least two wrong ones there. The
  checkers are kept out of this repository because they give the answers away.
- Lab 20: the checker passed a real upgrade from v1.36.8 to v1.37.4. Its wrong states
  (a package not held, a cordoned node) were graded on the cluster before upgrading.

etcd backup and restore stays as an extra exercise: it is not a separate objective.
