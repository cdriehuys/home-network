resource "kubernetes_persistent_volume" "nfs_media" {
  metadata {
    name = "nfs-media"
  }

  spec {
    access_modes       = ["ReadWriteMany"]
    storage_class_name = "nfs-shared"
    capacity = {
      storage = "1Gi"
    }
    persistent_volume_source {
      nfs {
        path   = "/mnt/Primary/Media"
        server = "freenas.lan.qidux.com"
      }
    }
  }
}

resource "kubernetes_persistent_volume" "backups" {
  metadata {
    name = "nfs-media-backups"
  }

  spec {
    access_modes       = ["ReadWriteMany"]
    storage_class_name = "nfs-shared"
    capacity = {
      storage = "1Gi"
    }
    persistent_volume_source {
      nfs {
        path   = "/mnt/Primary/backups/media-downloaders"
        server = "freenas.lan.qidux.com"
      }
    }
  }
}

resource "kubernetes_namespace" "media" {
  metadata {
    name = "media"
  }
}

resource "kubernetes_persistent_volume_claim" "nfs_media_backups" {
  metadata {
    name      = "nfs-media-backups"
    namespace = kubernetes_namespace.media.metadata[0].name
  }

  spec {
    access_modes       = ["ReadWriteMany"]
    storage_class_name = "nfs-shared"
    volume_name        = "nfs-media-backups"

    resources {
      requests = {
        storage = "1Gi"
      }
    }
  }
}

resource "kubernetes_persistent_volume_claim" "nfs_media" {
  metadata {
    name      = "nfs-media"
    namespace = kubernetes_namespace.media.metadata[0].name
  }

  spec {
    access_modes       = ["ReadWriteMany"]
    storage_class_name = "nfs-shared"
    volume_name        = "nfs-media"

    resources {
      requests = {
        storage = "1Gi"
      }
    }
  }
}

# Mounts credentialed SMB shares as static PVs. Volumes and their credentials
# live with the workloads that use them; this only installs the driver.
resource "helm_release" "csi_driver_smb" {
  depends_on = [helm_release.cilium]
  name       = "csi-driver-smb"
  repository = "https://raw.githubusercontent.com/kubernetes-csi/csi-driver-smb/master/charts"
  chart      = "csi-driver-smb"
  version    = "1.20.4"
  namespace  = "kube-system"
}

# Proxmox CSI: block volumes on local-lvm, hot-plugged into whichever VM runs
# the pod. See docs/decisions/0007-block-storage-csi.md. The API token is made
# by metal/ (metal/csi.tf) and read from its state, in the same workspace.
# The encryption block in main.tf decrypts it.
data "terraform_remote_state" "metal" {
  backend   = "s3"
  workspace = terraform.workspace

  config = {
    bucket = "cdriehuys-homelab-tofu-state"
    key    = "metal/terraform.tfstate"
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
}

variable "proxmox_region" {
  type        = string
  description = "Region name the CSI plugin uses for the Proxmox host. Any name, as long as the config and node labels match."
  default     = "homelab"
}

variable "proxmox_node" {
  type        = string
  description = "Proxmox node the k3s VMs run on. Used as the zone label."
  default     = "pve"
}

# The plugin finds a volume's VM through these labels and refuses local-lvm
# volumes without the zone. k3s --node-label only applies when a node joins,
# so set them here.
data "kubernetes_nodes" "all" {}

resource "kubernetes_labels" "proxmox_topology" {
  for_each = toset([for node in data.kubernetes_nodes.all.nodes : node.metadata[0].name])

  api_version = "v1"
  kind        = "Node"
  # Own field manager: kubernetes_labels removes labels its manager set that
  # aren't in its own list, so sharing the default ("Terraform") with
  # zwave.tf would make each strip the other's labels on the Z-Wave node.
  field_manager = "terraform-proxmox-topology"

  metadata {
    name = each.key
  }

  labels = {
    "topology.kubernetes.io/region" = var.proxmox_region
    "topology.kubernetes.io/zone"   = var.proxmox_node
  }
}

resource "kubernetes_namespace" "csi_proxmox" {
  metadata {
    name = "csi-proxmox"
    labels = {
      "pod-security.kubernetes.io/enforce" = "privileged"
    }
  }
}

resource "helm_release" "proxmox_csi_plugin" {
  depends_on = [helm_release.cilium, kubernetes_labels.proxmox_topology]

  name       = "proxmox-csi-plugin"
  repository = "oci://ghcr.io/sergelogvinov/charts"
  chart      = "proxmox-csi-plugin"
  version    = "0.5.17"
  namespace  = kubernetes_namespace.csi_proxmox.metadata[0].name

  values = [yamlencode({
    config = {
      clusters = [{
        url          = "https://pve.lan.qidux.com:8006/api2/json"
        insecure     = false
        token_id     = data.terraform_remote_state.metal.outputs.csi_token.id
        token_secret = data.terraform_remote_state.metal.outputs.csi_token.secret
        region       = var.proxmox_region
      }]
    }

    storageClass = [{
      name    = "proxmox"
      storage = "local-lvm"
      fstype  = "ext4"
      # Argo CD prunes, so deleting an app's directory deletes its PVC. Retain
      # keeps the disk; remove leftover disks by hand.
      reclaimPolicy = "Retain"
      # Include the disk in the nightly backup of the VM it's attached to.
      extraParameters = {
        backup = "true"
      }
      annotations = {
        "storageclass.kubernetes.io/is-default-class" = "true"
      }
    }]
  })]
}
