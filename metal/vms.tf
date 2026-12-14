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
      for i in range(var.agent_count) : "${local.instance}-agent-${i + 1}" => {
        cpu    = var.agent_cpu
        memory = var.agent_memory
        disk   = var.agent_disk
        ip     = cidrhost(var.network_cidr, var.first_ip + 1 + i)
      }
    },
  )
}

# Every template on the host. var.vm_template picks one by name.
data "proxmox_virtual_environment_vms" "templates" {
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
  template_ids_by_name = {
    for vm in data.proxmox_virtual_environment_vms.templates.vms : vm.name => vm.vm_id
  }
  template_vm_id = lookup(local.template_ids_by_name, var.vm_template, null)
}

resource "proxmox_virtual_environment_vm" "k8s" {
  for_each = local.nodes

  name        = each.key
  description = "Managed by Terraform"
  tags        = ["debian", "k8s", "terraform"]

  node_name = "pve"

  clone {
    vm_id = local.template_vm_id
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
    for_each = each.key == local.zwave_node ? local.zwave_mappings : []

    content {
      mapping = usb.value
    }
  }

  lifecycle {
    # A changed clone replaces the VM. Ignoring it means a new vm_template
    # reaches only new VMs and ones replaced on purpose with
    # `tofu apply -replace`, one at a time (docs/runbooks/k8s-replace-agent.md).
    ignore_changes = [clone]

    precondition {
      condition     = local.template_vm_id != null
      error_message = "No template named \"${var.vm_template}\" on the host. Build one with `just create-vm-template` and set vm_template to its name. Templates found: ${jsonencode(sort(keys(local.template_ids_by_name)))}."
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

output "zwave_node" {
  description = "VM, and so k3s node, that has the Z-Wave stick, or \"\". Read by platform/."
  value       = local.zwave_node
}

output "vm_template" {
  description = "The template new VMs clone. Templates no instance names can be deleted."
  value       = var.vm_template
}
