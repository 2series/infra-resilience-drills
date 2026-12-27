# 01 — Rebuildable Multi-Node Kubernetes Cluster

End-to-end pattern for rebuilding a 3-node Kubernetes cluster from an empty cloud account using **Terraform** (infrastructure + generated inventory), **Ansible** (idempotent node prep + `kubeadm`), and **Argo CD** (declarative GitOps releases).

## The 6 Operational Rules Behind This Code

1. **Fix the code, never the node.** If a build fails mid-run, patch the Terraform or Ansible code—not the live VM—so the next rebuild from zero succeeds cleanly.
2. **Generated inventory eliminates drift.** Terraform owns the node count (`count = 3`) and writes `inventory.ini` directly via `local_file`, so IPs and roles are never hardcoded twice.
3. **True idempotency (`changed=0` on repeat runs).** Nightly reruns break when imperative commands (`kubeadm init`, `kubeadm join`, `modprobe`, `swapoff`) run blindly. Guarding bootstrap tasks with `creates:` and checking actual state keeps repeat runs green.
4. **Git is the single source of truth.** Argo CD reconciles the live cluster continuously (`prune: true`, `selfHeal: true`). A release is a commit, a rollback is a `git revert`, and a manual `kubectl edit` is drift.
5. **Short-lived, attributed join tokens.** Temporary node access uses time-bounded bootstrap tokens rather than long-lived credentials:

```bash
kubeadm token create \
  --ttl 2h \
  --description "temp-worker-onboarding" \
  --print-join-command
```

6. **Mandatory teardown.** Non-persistent lab clusters are destroyed immediately after verification (`terraform destroy`) so forgotten nodes never run up idle cloud bills.

## Files in This Directory

- `main.tf` — Provisions 3 tagged Ubuntu nodes (`k8s-cp-0`, `k8s-worker-1`, `k8s-worker-2`) and generates `inventory.ini`.
- `site.yml` — Prepares nodes (`swapoff`, kernel modules, `containerd` with `SystemdCgroup = true`, pinned Kubernetes packages) and runs `kubeadm init` / `join` idempotently.
- `argocd-app.yaml` — Declarative Argo CD `Application` manifest with automated `prune` and `selfHeal`.

## Usage

```bash
# 1. Provision 3 labeled nodes and generate Ansible inventory
cd 01-iac-cluster
terraform init
terraform apply

# 2. Prepare nodes and bootstrap kubeadm control plane + workers
ansible-playbook -i inventory.ini site.yml

# 3. Verify idempotency (target: changed=0 failed=0 on every node)
ansible-playbook -i inventory.ini site.yml

# 4. Install pod CNI (Cilium) and register the Argo CD Application
cilium install
kubectl apply -f argocd-app.yaml

# 5. Tear down when finished
terraform destroy
```

## Notes on Certificates & Rolling Upgrades

- Keep Kubernetes packages **held/pinned** (`dpkg_selections: hold`) to prevent version skew across newly joined nodes.
- Node upgrade plays must run with **`serial: 1`** (drain → upgrade → uncordon one node at a time) so workloads remain available.
- `kubeadm` cluster certificates expire annually — inspect with `kubeadm certs check-expiration` and renew with `kubeadm certs renew all`.
