# The k3s VMs, cloned from a Packer template (metal/packer/). See
# docs/systems/proxmox.md#how-vms-are-built.

locals {
  # VM name => size and static IP. The server comes first in the IP range,
  # then the agents.
  nodes = merge(
    {
      (local.server_name) = {
        cpu    = var.server_cpu
        memory = var.server_memory
        disk   = var.server_disk
        ip     = cidrhost(var.network_cidr, var.first_ip)
      }
    },
    {
      for i in range(var.agent_count) : "${var.vm_name_prefix}-agent-${i + 1}" => {
        cpu    = var.agent_cpu
        memory = var.agent_memory
        disk   = var.agent_disk
        ip     = cidrhost(var.network_cidr, var.first_ip + 1 + i)
      }
    },
  )
}

data "proxmox_virtual_environment_vms" "debian_templates" {
  tags = ["debian_12", "template"]

  filter {
    name   = "template"
    values = [true]
  }

  filter {
    name   = "status"
    values = ["stopped"]
  }
}

locals {
  debian_template_vms_by_name = {
    for vm in data.proxmox_virtual_environment_vms.debian_templates.vms : vm.name => vm.vm_id
  }
  debian_template_names  = sort(keys(local.debian_template_vms_by_name))
  debian_template_latest = local.debian_template_vms_by_name[local.debian_template_names[length(local.debian_template_names) - 1]]
}

resource "proxmox_virtual_environment_vm" "k8s" {
  for_each = local.nodes

  name        = each.key
  description = "Managed by Terraform"
  tags        = ["debian", "k8s", "terraform"]

  node_name = "pve"

  clone {
    vm_id = local.debian_template_latest
  }

  cpu {
    cores = each.value.cpu
    type  = "x86-64-v2-AES"
  }

  memory {
    dedicated = each.value.memory
    // Floating set to same value to enable ballooning
    floating = each.value.memory
  }

  # A clone keeps the Packer template's disk settings, so declare them here
  # with the template's values. With the provider's defaults instead, the
  # second apply changes them and its resize fails with "Cannot shrink".
  disk {
    interface = "scsi0"
    size      = each.value.disk
    iothread  = true
    replicate = false
  }

  initialization {
    ip_config {
      ipv4 {
        address = "${each.value.ip}/24"
        gateway = "192.168.1.1"
      }
    }

    user_account {
      keys     = [trimspace(tls_private_key.provisioning_key.public_key_openssh)]
      username = "provisioning"
    }
  }

  network_device {
    bridge = "vmbr0"
  }

  dynamic "usb" {
    for_each = each.key == var.zwave_vm ? local.zwave_mappings : []

    content {
      mapping = usb.value
    }
  }
}

output "vms" {
  description = "A mapping of VM names to their IPv4 addresses"
  value = {
    for name, vm in proxmox_virtual_environment_vm.k8s :
    name => [for ip in vm.ipv4_addresses : ip if length(ip) > 0 ? startswith(ip[0], "192.168.") : false][0][0]
  }
}
