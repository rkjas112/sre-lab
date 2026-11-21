# Hard-set (not ?=): never inherit another profile from the shell.
export AWS_PROFILE := lab
export AWS_REGION  := ap-southeast-2

# Terraform cannot read `aws login` sessions directly. It gets a repo-local profile whose credential_process
# asks the CLI for fresh credentials whenever the old ones expire, so long applies don't die midway.
# ~/.aws/config is never modified; .aws-tf-config is gitignored and holds no secrets.
TF_AWS_CONFIG := $(CURDIR)/.aws-tf-config
TF      := AWS_CONFIG_FILE=$(TF_AWS_CONFIG) AWS_PROFILE=lab-tf terraform -chdir=infra
# macOS make 3.81 doesn't pass exported vars to $(shell), so name the profile explicitly.
ACCOUNT  = $(shell aws sts get-caller-identity --profile $(AWS_PROFILE) --query Account --output text)
MYIP     = $(shell curl -s https://checkip.amazonaws.com)

.PHONY: init plan apply fmt validate kubeconfig

$(TF_AWS_CONFIG):
	printf '[profile lab-tf]\nregion = $(AWS_REGION)\ncredential_process = env AWS_CONFIG_FILE=$(HOME)/.aws/config aws configure export-credentials --profile $(AWS_PROFILE) --format process\n' > $@

init plan apply validate: $(TF_AWS_CONFIG)

init: ## Configure the S3 backend (bucket name built from the account ID, never stored in Git)
	$(TF) init -backend-config="bucket=sre-lab-tfstate-$(ACCOUNT)"

fmt:
	$(TF) fmt -recursive

validate:
	$(TF) validate

plan: ## Plan with the API endpoint open only to your current IP; writes infra/tfplan
	$(TF) plan -var 'admin_cidrs=["$(MYIP)/32"]' -out=tfplan

apply: ## Applies exactly the saved plan
	$(TF) apply tfplan

kubeconfig:
	aws eks update-kubeconfig --name sre-lab --alias sre-lab
