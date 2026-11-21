# Hard-set (not ?=): never inherit another profile from the shell.
export AWS_PROFILE := lab
export AWS_REGION  := ap-southeast-2

# Terraform cannot read `aws login` sessions directly. It gets a repo-local profile whose credential_process
# asks the CLI for fresh credentials whenever the old ones expire, so long applies don't die midway.
# ~/.aws/config is never modified; .aws-tf-config is gitignored and holds no secrets.
TF_AWS_CONFIG := $(CURDIR)/.aws-tf-config
TFENV   := AWS_CONFIG_FILE=$(TF_AWS_CONFIG) AWS_PROFILE=lab-tf
TF      := $(TFENV) terraform -chdir=infra
TFB     := $(TFENV) terraform -chdir=infra/base
# macOS make 3.81 doesn't pass exported vars to $(shell), so name the profile explicitly.
ACCOUNT  = $(shell aws sts get-caller-identity --profile $(AWS_PROFILE) --query Account --output text)
MYIP     = $(shell curl -s https://checkip.amazonaws.com)
TFVARS   = -var 'admin_cidrs=["$(MYIP)/32"]'

.PHONY: up down init plan apply destroy-tf fmt validate kubeconfig base-init base-plan base-apply

$(TF_AWS_CONFIG):
	printf '[profile lab-tf]\nregion = $(AWS_REGION)\ncredential_process = env AWS_CONFIG_FILE=$(HOME)/.aws/config aws configure export-credentials --profile $(AWS_PROFILE) --format process\n' > $@

init plan apply validate destroy-tf base-init base-plan base-apply: $(TF_AWS_CONFIG)

## ---- Everyday ----
up: init plan apply kubeconfig ## Build the whole cluster; Argo CD then syncs everything else from Git

down: ## Delete controller-made resources first, then terraform destroy (keeps state bucket and infra/base)
	./scripts/down.sh

## ---- Cluster root (infra/) ----
init: ## Configure the S3 backend (bucket name built from the account ID, never stored in Git)
	$(TF) init -backend-config="bucket=sre-lab-tfstate-$(ACCOUNT)"

plan: ## Plan with the API endpoint open only to your current IP; writes infra/tfplan
	$(TF) plan $(TFVARS) -out=tfplan

apply: ## Applies exactly the saved plan
	$(TF) apply tfplan

destroy-tf:
	$(TF) destroy $(TFVARS) -auto-approve

fmt:
	$(TF) fmt -recursive

validate:
	$(TF) validate

kubeconfig:
	aws eks update-kubeconfig --profile $(AWS_PROFILE) --region $(AWS_REGION) --name sre-lab --alias sre-lab

## ---- Persistent root (infra/base/): ECR, GitHub OIDC, secrets. Not destroyed by make down. ----
base-init:
	$(TFB) init -backend-config="bucket=sre-lab-tfstate-$(ACCOUNT)"

base-plan:
	$(TFB) plan -out=tfplan

base-apply:
	$(TFB) apply tfplan
