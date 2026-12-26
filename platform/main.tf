terraform {
  required_version = ">= 1.8"

  # State backend and encryption as in metal/main.tf: one workspace per
  # instance, named after it. The default workspace isn't used.
  backend "s3" {
    bucket = "cdriehuys-homelab-tofu-state"
    key    = "platform/terraform.tfstate"
    region = "us-west-002"
    endpoints = {
      s3 = "https://s3.us-west-002.backblazeb2.com"
    }

    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_s3_checksum            = true
  }

  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }

    # metal's state, read in storage.tf, uses the same passphrase.
    remote_state_data_sources {
      default {
        method = method.aes_gcm.state
      }
    }
  }

  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.16"
    }

    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.33"
    }
  }
}

variable "state_passphrase" {
  type        = string
  description = "Encrypts state and plans. Password manager: \"Homelab OpenTofu state passphrase\"."
  sensitive   = true
}

# Each instance sets its values in <workspace>.tfvars, which
# `just new-instance` writes. See docs/systems/kubernetes.md#instances.

variable "apps_domain" {
  type        = string
  description = "Apps are <name>.<apps_domain> on every instance. DNS points it at the live instance (ADR 0016)."
  default     = "apps.lan.qidux.com"
}

locals {
  # The instance's pet name (ADR 0016).
  instance = terraform.workspace

  # This instance's own names, such as Argo CD, whichever instance is live.
  instance_domain = "${local.instance}.lan.qidux.com"

  # Written by `just metal-fetch-kubeconfig`, one file per instance.
  kubeconfig = "./.kubeconfig.${local.instance}"

  argocd_hostname = "argocd.${local.instance_domain}"
}

# Every instance is a named workspace: `just new-instance` picks the name.
resource "terraform_data" "instance" {
  input = local.instance

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z]+$", local.instance)) && local.instance != "default"
      error_message = "Set TF_WORKSPACE to the instance's pet name (one lowercase word), not \"${local.instance}\". See docs/systems/kubernetes.md#instances."
    }
  }
}

provider "helm" {
  kubernetes {
    config_path = local.kubeconfig
  }
}

provider "kubernetes" {
  config_path = local.kubeconfig
}

resource "helm_release" "cilium" {
  name       = "cilium"
  repository = "https://helm.cilium.io/"
  chart      = "cilium"
  version    = "1.20.5"

  namespace        = "cilium"
  create_namespace = true

  set {
    name  = "operator.replicas"
    value = "1"
  }

  set {
    name  = "prometheus.enabled"
    value = "true"
  }
}

locals {
  argocd_namespace = kubernetes_namespace.argocd.metadata[0].name
}

resource "kubernetes_namespace" "argocd" {
  metadata {
    name = "argocd"
    labels = {
      name = "argocd"
    }
  }
}

resource "helm_release" "argocd" {
  depends_on = [helm_release.cilium]

  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = "10.20.14"

  namespace = local.argocd_namespace

  set_list {
    name  = "server.extraArgs"
    value = ["--insecure"]
  }

  set {
    name  = "global.domain"
    value = local.argocd_hostname
  }
}

resource "kubernetes_ingress_v1" "argocd_ingress" {
  metadata {
    name      = "argocd-ingress"
    namespace = local.argocd_namespace
  }

  spec {
    rule {
      host = local.argocd_hostname
      http {
        path {
          path      = "/"
          path_type = "Prefix"
          backend {
            service {
              name = "argocd-server"
              port {
                name = "http"
              }
            }
          }
        }
      }
    }

    tls {
      hosts = [local.argocd_hostname]
      # reflector copies it here from default, see
      # charts/certificates/templates/wildcard-certificate.yaml.
      secret_name = "lan-wildcard-tls"
    }
  }
}

output "argocd_hostname" {
  description = "Argo CD's hostname, for the argocd CLI."
  value       = local.argocd_hostname
}
