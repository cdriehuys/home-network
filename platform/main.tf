terraform {
  required_version = ">= 1.8"

  # State backend and encryption as in metal/main.tf: one workspace per
  # instance, production in the default workspace.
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
      version = "~> 2"
    }

    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2"
    }
  }
}

variable "state_passphrase" {
  type        = string
  description = "Encrypts state and plans. Password manager: \"Homelab OpenTofu state passphrase\"."
  sensitive   = true
}

# The defaults are production's values. Other instances set them in
# <workspace>.tfvars, see docs/systems/kubernetes.md#instances.
variable "ingress_domain" {
  type        = string
  description = "Ingresses are <name>.<ingress_domain>, covered by the wildcard certificate. Resolves through unbound_static_routes in provisioning/."
  default     = "proxy2.lan.qidux.com"
}

locals {
  # "production" for the default workspace, else the workspace name.
  instance = terraform.workspace == "default" ? "production" : terraform.workspace

  # Written by `just metal-fetch-kubeconfig`, one file per instance.
  kubeconfig = local.instance == "production" ? "./.kubeconfig" : "./.kubeconfig.${local.instance}"

  argocd_hostname = "argocd.${var.ingress_domain}"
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
  version    = "1.17.0"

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
  argocd_namespace   = kubernetes_namespace.argocd.metadata[0].name
  argocd_provisioner = "provisioner"

  argocd_rbac_policy = <<EOF
g, ${local.argocd_provisioner}, role:admin
EOF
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
  version    = "7.6.9"

  namespace = local.argocd_namespace

  set_list {
    name  = "server.extraArgs"
    value = ["--insecure"]
  }

  set {
    name  = "global.domain"
    value = local.argocd_hostname
  }

  set {
    name  = "configs.cm.accounts\\.${local.argocd_provisioner}"
    value = "apiKey\\, login"
  }

  set {
    name  = "configs.rbac.policy\\.csv"
    value = replace(local.argocd_rbac_policy, ",", "\\,")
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
