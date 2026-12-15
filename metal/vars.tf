variable "proxmox_api_token" {
  type        = string
  description = "terraform@pve API token, <id>=<secret>. Set as TF_VAR_proxmox_api_token in .env."
}

variable "network_cidr" {
  type        = string
  description = "CIDR block for the network"
  default     = "192.168.1.0/24"
}

variable "zwave_agent" {
  type        = number
  description = "Number of the agent that gets the Z-Wave stick, or 0 for none. Only the live instance has it: see docs/systems/home-assistant.md."
  default     = 0

  validation {
    condition     = var.zwave_agent >= 0 && var.zwave_agent <= var.agent_count
    error_message = "zwave_agent must be 0 (none) or the number of an existing agent."
  }
}

variable "state_passphrase" {
  type        = string
  description = "Encrypts state and plans. Password manager: \"Homelab OpenTofu state passphrase\"."
  sensitive   = true
}

# Each instance sets these in <workspace>.tfvars, which `just new-instance`
# writes. See docs/systems/kubernetes.md#instances.

variable "first_ip" {
  type        = number
  description = "Host number in network_cidr of the server: the start of IP block A (16) or B (24). Agents follow it."

  validation {
    condition     = contains([16, 24], var.first_ip)
    error_message = "first_ip must start an IP block: 16 (A, .16-.23) or 24 (B, .24-.31). See docs/systems/proxmox.md."
  }
}

variable "vm_template" {
  type        = string
  description = "Name of the Packer template new VMs clone. Changing it doesn't touch existing VMs: see docs/runbooks/k8s-replace-agent.md."
  default     = "debian-13.8.0-amd64-netinst-2026-12-12T18-27-23"
}

variable "agent_count" {
  type        = number
  description = "Number of agent VMs."
  default     = 3

  validation {
    condition     = var.agent_count >= 1 && var.agent_count <= 7
    error_message = "agent_count must be 1-7: the server and the agents share an 8-address IP block."
  }
}

variable "server_cpu" {
  type    = number
  default = 2
}

variable "server_memory" {
  type        = number
  description = "Server RAM in MB. Control plane only (ADR 0013), but k3s needs more than 2 GB."
  default     = 4096
}

variable "server_disk" {
  type        = number
  description = "Server disk in GB."
  default     = 40
}

variable "agent_cpu" {
  type    = number
  default = 2
}

variable "agent_memory" {
  type        = number
  description = "Agent RAM in MB."
  default     = 4096
}

variable "agent_disk" {
  type        = number
  description = "Agent disk in GB."
  default     = 30
}
