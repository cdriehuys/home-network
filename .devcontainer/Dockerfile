FROM mcr.microsoft.com/devcontainers/python:3.11-bookworm

ENV ANSIBLE_HOST_KEY_CHECKING=False \
    ANSIBLE_VAULT_PASSWORD_FILE=/workspaces/home-network/provisioning/.vault_password \
    PIP_NO_CACHE_DIR=off \
    KUBECONFIG=/workspaces/home-network/platform/.kubeconfig \
    # `uv sync` installs Ansible here, from pyproject.toml.
    PATH=/workspaces/home-network/.venv/bin:$PATH

RUN \
    # Hashicorp signing key
    wget -O- https://apt.releases.hashicorp.com/gpg | gpg --dearmor > /usr/share/keyrings/hashicorp-archive-keyring.gpg \
    # Hashicorp repositories
    && echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | tee /etc/apt/sources.list.d/hashicorp.list \
    # Pick up repo changes
    && apt-get update \
    # Install:
    # - Packer (from the Hashicorp repo)
    # - Kubernetes client
    # - sshpass in order to connect to newly provisioned hosts with a username/
    #   password to upload an SSH key.
    && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        kubernetes-client \
        packer \
        sshpass

# ArgoCD CLI
RUN curl -sSL -o argocd-linux-amd64 https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64 \
    && install -m 555 argocd-linux-amd64 /usr/local/bin/argocd \
    && rm argocd-linux-amd64

ARG HELM_VERSION=3.16.2
ARG HELM_CHECKSUM=9318379b847e333460d33d291d4c088156299a26cd93d570a7f5d0c36e50b5bb
RUN curl -sSL -o /tmp/helm.tar.gz https://get.helm.sh/helm-v${HELM_VERSION}-linux-amd64.tar.gz \
    && echo "${HELM_CHECKSUM} /tmp/helm.tar.gz" | sha256sum -c - \
    && tar -C /tmp -xzf /tmp/helm.tar.gz \
    && install /tmp/linux-amd64/helm /usr/local/bin/helm \
    && rm /tmp/helm.tar.gz

ARG KUBESEAL_VERSION=0.27.3
RUN curl -OL "https://github.com/bitnami-labs/sealed-secrets/releases/download/v${KUBESEAL_VERSION}/kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz" \
    && tar -xvzf "kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz" kubeseal \
    && install -m 755 kubeseal /usr/local/bin/kubeseal \
    && rm -f "kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz"

# OpenTofu, next to Terraform until all stacks have moved (#45).
ARG TOFU_VERSION=1.13.11
ARG TOFU_CHECKSUM=a1a6709a90d0e83a8ad8108df9a1aeec7e9d33127670e5a4ccbe244125a79e44
RUN curl -sSL -o /tmp/tofu.tar.gz "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_linux_amd64.tar.gz" \
    && echo "${TOFU_CHECKSUM} /tmp/tofu.tar.gz" | sha256sum -c - \
    && tar -C /tmp -xzf /tmp/tofu.tar.gz tofu \
    && install /tmp/tofu /usr/local/bin/tofu \
    && rm /tmp/tofu.tar.gz /tmp/tofu

# uv installs the Python tools in pyproject.toml into .venv, and runs scripts
# that declare their own dependencies (PEP 723), such as scripts/b2-state-bucket.py.
COPY --from=ghcr.io/astral-sh/uv:0.13.14 /uv /uvx /usr/local/bin/

# Completions system-wide
RUN kubectl completion zsh > "/usr/share/zsh/vendor-completions/_kubectl" \
    && argocd completion zsh > "/usr/share/zsh/vendor-completions/_argocd" \
    && helm completion zsh > "/usr/share/zsh/vendor-completions/_helm"

# Competions just for the user
USER vscode
RUN packer -autocomplete-install \
    && tofu -install-autocomplete

# Install `just` locally. This will be available from apt in Debian 13.
RUN pipx install rust-just \
    && just --completions zsh | sudo tee /usr/share/zsh/vendor-completions/_just
