# infra-resilience-drills

[![CI Validation](https://github.com/2series/infra-resilience-drills/actions/workflows/ci.yml/badge.svg)](https://github.com/2series/infra-resilience-drills/actions/workflows/ci.yml)
![Go Version](https://img.shields.io/badge/Go-1.22+-00ADD8?style=flat-square&logo=go)
![Terraform Version](https://img.shields.io/badge/Terraform-1.9+-7B42BC?style=flat-square&logo=terraform)
![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.31-326CE5?style=flat-square&logo=kubernetes)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

Reproducible failure injection, disaster recovery, and observability experiments run against real infrastructure. This repository documents exact failure states, Prometheus alerting rules, recovery procedures, and operational triage runbooks.

---

## 🏗️ Resilience Drills Matrix

| Directory | Core Technologies | Focus & Failure Mode Addressed | Verification & Safety Guarantees |
|---|---|---|---|
| [`01-iac-cluster/`](./01-iac-cluster/) | `Terraform` · `Ansible` · `kubeadm` · `Argo CD` | Cluster rebuild from zero; node configuration drift | Idempotent playbook (`changed=0` on 2nd run), pinned K8s binaries, short-lived join tokens. |
| [`02-etcd-backup-restore/`](./02-etcd-backup-restore/) | `etcdutl` · `Bash` · `SHA-256` | Control-plane state loss & watch cache desync | `--bump-revision` (above observed cluster revisions) + `--mark-compacted` to force Kubernetes informer cache relisting; non-destructive restore guard. |
| [`03-observability-chaos/`](./03-observability-chaos/) | `PromQL` · `tc-netem` · `iptables` · `Linux SRE` | L2–L7 network latency, packet loss & DNS outages | Controlled fault injection (`break-network.sh` resets interface to unmanaged state) paired with USE saturation rules and diagnostic triage runbook. |
| [`04-chaos-agent/`](./04-chaos-agent/) | `Go 1.22` · `net/http` · `runtime` | Application runtime telemetry & health probes | Microservice exposing `/healthz` (Go runtime memory allocation and active goroutines) and `/metrics` (Prometheus gauge format) with unit tests. |

---

## ⚡ Architectural Invariants

1. **Fix the code, never the node:** Provisioning or recovery drift is resolved by updating Ansible playbooks or Terraform configurations, ensuring full reproducibility from zero.
2. **Safe recovery over in-place mutation:** Disaster recovery targets isolated directories and requires explicit revision bumping to force cache re-syncing across surviving controllers.
3. **Controlled fault boundaries:** Injected kernel delays and packet drops operate under explicit parameters with a dedicated reset command to restore nominal interface state.
4. **Pinned dependencies:** Toolchain versions (Terraform provider locks, pinned Kubernetes apt packages, and Go module definitions) prevent silent upstream runtime drift.

---

## 🛠️ Quickstart Verification

Run the complete suite of linters, syntax validators, and tests locally:

```bash
# 1. Validate YAML syntax and formatting
yamllint -d "{extends: relaxed, rules: {line-length: disable}}" .

# 2. Check shell script safety (POSIX / Bash compliance)
shellcheck 02-etcd-backup-restore/*.sh 03-observability-chaos/*.sh

# 3. Validate Terraform formatting and configurations
terraform -chdir=01-iac-cluster fmt -check -recursive
terraform -chdir=01-iac-cluster init -backend=false
terraform -chdir=01-iac-cluster validate

# 4. Verify Ansible playbook syntax
ansible-playbook --syntax-check 01-iac-cluster/site.yml

# 5. Run Go microservice unit tests
cd 04-chaos-agent && go test -v ./...
```
