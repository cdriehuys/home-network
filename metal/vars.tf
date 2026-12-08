variable "proxmox_api_token" {
    type = string
    description = "API token for authentication with proxmox."
}

variable "network_cidr" {
    type = string
    description = "CIDR block for the network"
    default = "192.168.1.0/24"
}

variable "zwave_vm" {
    type = string
    description = "VM that gets the Z-Wave stick. Must match zwave_node in platform/."
    default = "k8s-agent-1"
}
