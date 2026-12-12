FROM mcr.microsoft.com/devcontainers/python:3.14-trixie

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
    # - just
    # - Packer (from the Hashicorp repo)
    # - sshpass in order to connect to newly provisioned hosts with a username/
    #   password to upload an SSH key.
    && DEBIAN_FRONTEND=noninteractive apt-get install -y \
        just \
        packer \
        sshpass

# kubectl. Keep it within one minor version of k3s_version in
# metal/group_vars/all/k3s.yml.
ARG KUBECTL_VERSION=1.36.8
ARG KUBECTL_CHECKSUM=ce77dd448bc306a1dee7b5913fa805b2dd1d6039340b8032b17be1b1c0c79f4d
RUN curl -sSL -o /tmp/kubectl "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" \
    && echo "${KUBECTL_CHECKSUM} /tmp/kubectl" | sha256sum -c - \
    && install -m 755 /tmp/kubectl /usr/local/bin/kubectl \
    && rm /tmp/kubectl

# kubectl for the live v1.32 cluster, which is outside the supported skew of
# the kubectl above. Remove after the cutover (#27).
ARG KUBECTL_132_VERSION=1.32.13
ARG KUBECTL_132_CHECKSUM=db2ae479a63f3665d7f704ab18c0d4d4050144237980763221835b7305703c4c
RUN curl -sSL -o /tmp/kubectl "https://dl.k8s.io/release/v${KUBECTL_132_VERSION}/bin/linux/amd64/kubectl" \
    && echo "${KUBECTL_132_CHECKSUM} /tmp/kubectl" | sha256sum -c - \
    && install -m 755 /tmp/kubectl /usr/local/bin/kubectl-1.32 \
    && rm /tmp/kubectl

# ArgoCD CLI
RUN curl -sSL -o argocd-linux-amd64 https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64 \
    && install -m 555 argocd-linux-amd64 /usr/local/bin/argocd \
    && rm argocd-linux-amd64

ARG HELM_VERSION=3.22.2
ARG HELM_CHECKSUM=ceb5ab7ba9f8e973a79c23fe68b5932dbf4f943cb2de0679aaf54e68794a9ffd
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

# OpenTofu, for metal/ and platform/ (ADR 0010).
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
    && helm completion zsh > "/usr/share/zsh/vendor-completions/_helm" \
    && just --completions zsh > "/usr/share/zsh/vendor-completions/_just"

# Competions just for the user
USER vscode
RUN packer -autocomplete-install \
    && tofu -install-autocomplete
