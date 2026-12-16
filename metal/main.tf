terraform {
  required_version = ">= 1.8"

  # State backend and encryption as in tofu-hello/main.tf (ADR 0010). One
  # workspace per cluster instance, named after it (env:/<workspace>/<key>).
  # The default workspace isn't used. Credentials come
  # from AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY (.env).
  backend "s3" {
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

  # The passphrase comes from TF_VAR_state_passphrase (.env).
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
  }

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.125"
    }

    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.4"
    }
  }
}

provider "proxmox" {
  endpoint  = "https://pve.lan.qidux.com:8006"
  api_token = var.proxmox_api_token
  tmp_dir   = "/var/tmp"

  ssh {
    agent    = true
    username = "root"
  }
}

# The Z-Wave stick (Silicon Labs CP2102N). A mapping lets the terraform@pve
# token pass it through; a raw host ID needs root@pam. Moving it to another VM
# is one change to var.zwave_agent, see docs/systems/home-assistant.md.
# Mapping names are global on the host, so each instance's has its name.
resource "proxmox_hardware_mapping_usb" "zwave" {
  count = var.zwave_agent == 0 ? 0 : 1

  name    = "zwave-${local.instance}"
  comment = "Z-Wave stick for zwave-js"

  map = [
    {
      node = "pve"
      id   = "10c4:ea60"
    },
  ]
}

locals {
  # The instance's pet name (ADR 0016). It names the VMs, the Proxmox CSI
  # user and the USB mapping.
  instance = terraform.workspace

  server_name    = "${local.instance}-server"
  zwave_node     = var.zwave_agent == 0 ? "" : "${local.instance}-agent-${var.zwave_agent}"
  zwave_mappings = [for m in proxmox_hardware_mapping_usb.zwave : m.name]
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

resource "tls_private_key" "provisioning_key" {
  algorithm = "ED25519"
}

output "provisioning_key_private" {
  description = "SSH private key used to provision VMs"
  sensitive   = true
  value       = resource.tls_private_key.provisioning_key.private_key_openssh
}

output "provisioning_key_public" {
  description = "SSH public key for provisioning VMs"
  value       = resource.tls_private_key.provisioning_key.public_key_openssh
}
