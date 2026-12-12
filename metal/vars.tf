variable "proxmox_api_token" {
  type        = string
  description = "terraform@pve API token, <id>=<secret>. Set as TF_VAR_proxmox_api_token in .env."
}

variable "network_cidr" {
  type        = string
  description = "CIDR block for the network"
  default     = "192.168.1.0/24"
}

variable "zwave_vm" {
  type        = string
  description = "VM that gets the Z-Wave stick, or \"\" for none. Must match zwave_node in platform/."
  default     = "k8s-agent-1"
}

variable "state_passphrase" {
  type        = string
  description = "Encrypts state and plans. Password manager: \"Homelab OpenTofu state passphrase\"."
  sensitive   = true
}

# The defaults are production's values. Other instances set them in
# <workspace>.tfvars, see docs/systems/kubernetes.md#instances.

variable "vm_name_prefix" {
  type        = string
  description = "VMs are named <prefix>-server and <prefix>-agent-N. Unique per instance."
  default     = "k8s"
}

variable "first_ip" {
  type        = number
  description = "Host number in network_cidr of the server. Agents follow it. Must be free and outside the DHCP range."
  default     = 5
}

variable "vm_template" {
  type        = string
  description = "Name of the Packer template new VMs clone. Changing it doesn't touch existing VMs: see docs/runbooks/k8s-replace-agent.md."
  default     = "debian-12.7.0-amd64-netinst-2025-10-28T21-12-48"
}

variable "agent_count" {
  type        = number
  description = "Number of agent VMs."
  default     = 3
}

variable "server_cpu" {
  type    = number
  default = 2
}

variable "server_memory" {
  type        = number
  description = "Server RAM in MB. Control plane only (ADR 0013)."
  default     = 2048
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
