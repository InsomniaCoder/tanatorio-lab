SHELL := /bin/bash
AWS_DIR := infra/aws

.PHONY: fmt validate inventory bootstrap check

fmt:
	terraform -chdir=$(AWS_DIR) fmt -recursive

validate:
	terraform -chdir=$(AWS_DIR) init -backend=false
	terraform -chdir=$(AWS_DIR) validate

inventory:
	./scripts/render-inventory.sh

bootstrap:
	ansible-playbook -i ansible/inventory/hosts.yml ansible/bootstrap.yml

check:
	terraform -chdir=$(AWS_DIR) fmt -check -recursive
	ansible-playbook -i ansible/inventory/example.yml ansible/bootstrap.yml --syntax-check
