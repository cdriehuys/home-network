# The root Argo CD Application (app-of-apps, ADR 0012). It syncs the
# Application manifests at the top level of apps/, one per app. It never reads
# the apps' own directories: each child Application does that.

variable "apps_revision" {
  type        = string
  description = "Git revision the root Application reads apps/*.yaml from. A branch name tests unmerged Applications on another instance."
  default     = "HEAD"
}

variable "apps_include" {
  type        = string
  description = "Glob of apps/*.yaml files the root Application syncs, such as \"{homepage.yaml}\". Other instances limit it so they don't run apps that act on the outside world next to production."
  default     = "*.yaml"
}

# If there are manifests to deploy that shouldn't be public, put them in a
# private repo and populate this variable. A `private` app will be registered
# that deploys the manifests from the `k8s/` directory of that repo. Leave empty
# to skip private app setup.
variable "private_apps_repo" {
  type        = string
  description = "SSH URL of the private apps' repository, or \"\" for none."
  default     = ""
}

variable "private_apps_ssh_key" {
  type        = string
  description = "Private half of that repository's read-only GitHub deploy key."
  default     = ""
  sensitive   = true
}

locals {
  private_apps = var.private_apps_repo != ""
}

# Argo CD's credential for the private repository.
resource "kubernetes_secret" "private_apps_repo" {
  count = local.private_apps ? 1 : 0

  metadata {
    name      = "private-apps-repo"
    namespace = local.argocd_namespace
    labels = {
      "argocd.argoproj.io/secret-type" = "repository"
    }
  }

  data = {
    type          = "git"
    url           = var.private_apps_repo
    sshPrivateKey = var.private_apps_ssh_key
  }
}

resource "helm_release" "argocd_apps" {
  # Apps start only once everything they use is there: ingress certificates,
  # both CSI drivers, the NFS volumes and the Z-Wave node label.
  depends_on = [
    helm_release.argocd,
    helm_release.certificates,
    helm_release.reflector,
    helm_release.proxmox_csi_plugin,
    helm_release.csi_driver_smb,
    kubernetes_persistent_volume_claim.nfs_media,
    kubernetes_persistent_volume_claim.nfs_media_backups,
    kubernetes_labels.zwave_node,
    kubernetes_secret.private_apps_repo,
  ]

  name       = "argocd-apps"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"
  namespace  = local.argocd_namespace

  values = [yamlencode({
    applications = merge({
      root = {
        namespace = local.argocd_namespace
        project   = "default"
        # No finalizer: deleting the root leaves the apps running.
        source = {
          repoURL        = "https://github.com/cdriehuys/home-network.git"
          targetRevision = var.apps_revision
          path           = "apps"
          directory = {
            recurse = false
            include = var.apps_include
          }
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = local.argocd_namespace
        }
        syncPolicy = {
          automated = {
            prune    = true
            selfHeal = true
          }
          # Keep an app's sync policy when it's changed by hand: the runbooks
          # turn auto-sync off while they work on an app's volume.
          syncOptions = ["RespectIgnoreDifferences=true"]
        }
        ignoreDifferences = [{
          group        = "argoproj.io"
          kind         = "Application"
          jsonPointers = ["/spec/syncPolicy"]
        }]
      }
      }, local.private_apps ? {
      # The private repository holds only manifests, in k8s/.
      private = {
        namespace = local.argocd_namespace
        project   = "default"
        source = {
          repoURL        = var.private_apps_repo
          targetRevision = "HEAD"
          path           = "k8s"
          directory = {
            recurse = true
          }
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = "private"
        }
        syncPolicy = {
          automated = {
            prune    = true
            selfHeal = true
          }
          syncOptions = ["CreateNamespace=true"]
        }
      }
    } : {})
  })]
}
