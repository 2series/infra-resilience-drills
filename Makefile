.DEFAULT_GOAL := help

.PHONY: all help lint lint-yaml lint-shell lint-tf lint-ansible test test-go

help: ## Display available commands
	@echo "Usage: make [target]"
	@echo ""
	@echo "Targets:"
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z_-]+:.*?## / {printf "  %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

lint: lint-yaml lint-shell lint-tf lint-ansible ## Run all repository linters and syntax checks

lint-yaml: ## Validate YAML formatting and syntax
	yamllint -d "{extends: relaxed, rules: {line-length: disable}}" .

lint-shell: ## Run shellcheck on all shell scripts
	shellcheck 02-etcd-backup-restore/*.sh 03-observability-chaos/*.sh

lint-tf: ## Verify Terraform formatting and configuration validity
	terraform -chdir=01-iac-cluster fmt -check -recursive
	terraform -chdir=01-iac-cluster init -backend=false
	terraform -chdir=01-iac-cluster validate

lint-ansible: ## Verify Ansible playbook syntax
	ansible-playbook --syntax-check 01-iac-cluster/site.yml

test: test-go ## Run all automated test suites

test-go: ## Run Go microservice unit tests
	cd 04-chaos-agent && go test -v ./...

all: lint test ## Run full lint and test pipeline locally
