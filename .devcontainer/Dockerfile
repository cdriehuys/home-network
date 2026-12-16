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

# Each download below is checked against the checksum file published with
# its release, so Renovate's version bumps need no hand-edited hashes (ADR 0018).

# kubectl. Keep it within one minor version of k3s_version in
# metal/group_vars/all/k3s.yml.
# renovate: datasource=github-releases depName=kubernetes/kubernetes
ARG KUBECTL_VERSION=1.36.8
RUN curl -sSfL -o /tmp/kubectl "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" \
    && echo "$(curl -sSfL "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl.sha256") /tmp/kubectl" | sha256sum -c - \
    && install -m 755 /tmp/kubectl /usr/local/bin/kubectl \
    && rm /tmp/kubectl

# Argo CD CLI. Keep it at the server's version: the appVersion of the argo-cd
# chart in platform/main.tf.
# renovate: datasource=github-releases depName=argoproj/argo-cd
ARG ARGOCD_VERSION=3.6.6
RUN cd /tmp \
    && curl -sSfLO "https://github.com/argoproj/argo-cd/releases/download/v${ARGOCD_VERSION}/argocd-linux-amd64" \
    && curl -sSfL "https://github.com/argoproj/argo-cd/releases/download/v${ARGOCD_VERSION}/cli_checksums.txt" \
        | grep ' argocd-linux-amd64$' | sha256sum -c - \
    && install -m 555 argocd-linux-amd64 /usr/local/bin/argocd \
    && rm argocd-linux-amd64

# renovate: datasource=github-releases depName=helm/helm
ARG HELM_VERSION=3.22.2
RUN cd /tmp \
    && curl -sSfLO "https://get.helm.sh/helm-v${HELM_VERSION}-linux-amd64.tar.gz" \
    && curl -sSfL "https://get.helm.sh/helm-v${HELM_VERSION}-linux-amd64.tar.gz.sha256sum" | sha256sum -c - \
    && tar -xzf "helm-v${HELM_VERSION}-linux-amd64.tar.gz" \
    && install linux-amd64/helm /usr/local/bin/helm \
    && rm -r "helm-v${HELM_VERSION}-linux-amd64.tar.gz" linux-amd64

# renovate: datasource=github-releases depName=bitnami-labs/sealed-secrets
ARG KUBESEAL_VERSION=0.27.3
RUN cd /tmp \
    && curl -sSfLO "https://github.com/bitnami-labs/sealed-secrets/releases/download/v${KUBESEAL_VERSION}/kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz" \
    && curl -sSfL "https://github.com/bitnami-labs/sealed-secrets/releases/download/v${KUBESEAL_VERSION}/sealed-secrets_${KUBESEAL_VERSION}_checksums.txt" \
        | grep " kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz$" | sha256sum -c - \
    && tar -xzf "kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz" kubeseal \
    && install -m 755 kubeseal /usr/local/bin/kubeseal \
    && rm kubeseal "kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz"

# OpenTofu, for metal/ and platform/ (ADR 0010).
# renovate: datasource=github-releases depName=opentofu/opentofu
ARG TOFU_VERSION=1.13.11
RUN cd /tmp \
    && curl -sSfLO "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_linux_amd64.tar.gz" \
    && curl -sSfL "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_SHA256SUMS" \
        | grep " tofu_${TOFU_VERSION}_linux_amd64.tar.gz$" | sha256sum -c - \
    && tar -xzf "tofu_${TOFU_VERSION}_linux_amd64.tar.gz" tofu \
    && install tofu /usr/local/bin/tofu \
    && rm tofu "tofu_${TOFU_VERSION}_linux_amd64.tar.gz"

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

# Mount points for the credential volumes in devcontainer.json. Creating them
# here makes a new volume owned by vscode instead of root.
RUN mkdir -p /home/vscode/.claude /home/vscode/.config/gh
