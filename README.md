# infra-resilience-drills

[![CI Validation](https://github.com/2series/infra-resilience-drills/actions/workflows/ci.yml/badge.svg)](https://github.com/2series/infra-resilience-drills/actions/workflows/ci.yml)
![Go Version](https://img.shields.io/badge/Go-1.22+-00ADD8?style=flat-square&logo=go)
![Terraform Version](https://img.shields.io/badge/Terraform-1.9+-7B42BC?style=flat-square&logo=terraform)
![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.31-326CE5?style=flat-square&logo=kubernetes)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

Reproducible failure injection, disaster recovery, and observability experiments run against real infrastructure. This repository documents exact failure states, Prometheus/LogQL alert metrics, recovery steps, and architectural postmortems.

---

## 🏗️ Resilience Drills Matrix

| Directory | Core Technologies | Focus & Failure Mode Addressed | Verification & Safety Guarantees |
|---|---|---|---|
| [`01-iac-cluster/`](./01-iac-cluster/) | `Terraform` · `Ansible` · `kubeadm` · `Argo CD` | Cluster rebuild from zero; node drift | Idempotent playbook (`changed=0` on 2nd run), pinned K8s binaries, short-lived join tokens. |
| [`02-etcd-backup-restore/`](./02-etcd-backup-restore/) | `etcdutl` · `Bash` · `SHA-256` | Control-plane state loss & watch cache desync | `--bump-revision` + `--mark-compacted` to force informer cache relisting; zero-overwrite safety. |
| [`03-observability-chaos/`](./03-observability-chaos/) | `PromQL` · `tc-netem` · `iptables` · `Linux SRE` | L2–L7 network latency, packet loss & DNS outages | Reversible fault injection (`break-network.sh`) paired with strict USE saturation rules and triage runbooks. |
| [`04-chaos-agent/`](./04-chaos-agent/) | `Go 1.22` · `net/http` · `runtime` | Application-level telemetry & runtime socket health | Microservice exposing `/healthz` and `/metrics` (goroutine leaks, memory allocation) with unit tests. |

---

## ⚡ Architectural Invariants

1. **Fix the code, never the node:** If a provisioning or recovery sequence fails, the Ansible role or Terraform state is amended—never patched by hand on the live VM.
2. **Deterministic boundary validation:** All incoming payloads and events are validated at ingress with strict type contracts before database mutation.
3. **Cache invalidation on recovery:** Database and cluster state rollbacks explicitly bump revisions to invalidate surviving watcher caches.
4. **Zero-trust credential lifecycle:** Secrets are ephemeral and injected at runtime; zero static credentials in Git history.

---

## 🛠️ Quickstart Verification

```bash
# 1. Run all repository linters and syntax checks locally
ansible-playbook --syntax-check 01-iac-cluster/site.yml
terraform -chdir=01-iac-cluster fmt -check
shellcheck 02-etcd-backup-restore/*.sh 03-observability-chaos/*.sh

# 2. Run Go test suite
cd 04-chaos-agent && go test -v ./...
```
