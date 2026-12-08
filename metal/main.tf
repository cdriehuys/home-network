terraform {

  cloud {
    hostname     = "app.terraform.io"
    organization = "cdriehuys-lan"
    workspaces {
      tags = ["homelab"]
    }
  }

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.66"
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
# is one change to var.zwave_vm, see docs/systems/home-assistant.md.
resource "proxmox_virtual_environment_hardware_mapping_usb" "zwave" {
  name    = "zwave"
  comment = "Z-Wave stick for zwave-js"

  map = [
    {
      node = "pve"
      id   = "10c4:ea60"
    },
  ]
}

resource "tls_private_key" "provisioning_key" {
  algorithm = "ED25519"
}

module "k8s_server" {
  source = "./modules/debian-vm"

  name = "k8s-server"
  tags = ["k8s"]

  cpu_cores = 2
  memory = 4096
  disk_size = 40
  authorized_keys = [resource.tls_private_key.provisioning_key.public_key_openssh]

  ipv4_address = cidrhost(var.network_cidr, 5)

  usb_mappings = var.zwave_vm == "k8s-server" ? [proxmox_virtual_environment_hardware_mapping_usb.zwave.name] : []
}

module "k8s_agents" {
  source = "./modules/debian-vm"

  count = 3

  name = "k8s-agent-${count.index + 1}"
  tags = ["k8s"]

  cpu_cores = 2
  memory = 4096
  disk_size = 30
  authorized_keys = [resource.tls_private_key.provisioning_key.public_key_openssh]

  ipv4_address = cidrhost(var.network_cidr, 6 + count.index)

  usb_mappings = var.zwave_vm == "k8s-agent-${count.index + 1}" ? [proxmox_virtual_environment_hardware_mapping_usb.zwave.name] : []
}

output "provisioning_key_private" {
  description = "SSH private key used to provision VMs"
  sensitive = true
  value = resource.tls_private_key.provisioning_key.private_key_openssh
}

output "provisioning_key_public" {
  description = "SSH public key for provisioning VMs"
  value = resource.tls_private_key.provisioning_key.public_key_openssh
}

locals {
  k8s_agents = {
    for vm in module.k8s_agents : vm.name => vm.ipv4_address
  }
}

output "vms" {
  description = "A mapping of VM names to their IPv4 addresses"
  value = merge(local.k8s_agents, {
    "k8s-server" = module.k8s_server.ipv4_address
  })
}
