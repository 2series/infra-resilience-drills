# 2. Use kubeadm and Cilium for ephemeral multi-node clusters

Date: 2027-01-01

## Status
Accepted

## Context
We need a multi-node Kubernetes cluster provisioning pattern that runs in ephemeral cloud environments without incurring heavy proprietary managed-control-plane fees, while allowing deep inspection of kernel and network behavior.

## Decision Drivers
- **Reproducibility:** Must spin up cleanly from zero via Terraform and Ansible.
- **Inspectability:** Must allow direct control over kubelet flags, containerd cgroups, and CNI packet handling.
- **Idempotency:** Re-running configuration plays must result in zero unintended drift (`changed=0`).

## Considered Options
1. *AWS EKS / Managed Kubernetes:* Too much cloud abstraction for low-level chaos drills and high cost for ephemeral labs.
2. *K3s:* Lightweight, but hides too much of standard enterprise control-plane mechanics.
3. *Kubeadm + Cilium CNI:* Industry standard for raw node control, strict version pinning, and eBPF network observability.

## Decision
We use `kubeadm` combined with Ansible node preparation and Cilium CNI. State is declared in Terraform and emitted into generated inventories to eliminate manual IP duplication.

## Consequences
- **Positive:** Full visibility into control-plane bootstrap tokens, static pod manifests, and kernel netfilter/eBPF data paths.
- **Negative:** Requires explicit handling of OS prerequisites (swap, kernel modules, cgroups) via Ansible prior to `kubeadm init`.
