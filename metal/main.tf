terraform {
  required_version = ">= 1.8"

  # State backend and encryption as in tofu-hello/main.tf (ADR 0010). One
  # workspace per cluster instance: production is the default workspace
  # (state at the key), others are at env:/<workspace>/<key>. Credentials come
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
      version = "~> 4"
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
# is one change to var.zwave_vm, see docs/systems/home-assistant.md. The
# mapping name is global on the host, so only the instance with the stick
# makes it.
resource "proxmox_hardware_mapping_usb" "zwave" {
  count = var.zwave_vm == "" ? 0 : 1

  name    = "zwave"
  comment = "Z-Wave stick for zwave-js"

  map = [
    {
      node = "pve"
      id   = "10c4:ea60"
    },
  ]
}

locals {
  # "production" for the default workspace, else the workspace name.
  instance = terraform.workspace == "default" ? "production" : terraform.workspace

  server_name    = "${var.vm_name_prefix}-server"
  zwave_mappings = [for m in proxmox_hardware_mapping_usb.zwave : m.name]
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
