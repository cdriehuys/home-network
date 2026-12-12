variable "iso_url" {
  type        = string
  description = "URL to download the base image from."
  default     = "https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.7.0-amd64-netinst.iso"
}

variable "iso_checksum" {
  type        = string
  description = "Checksum for the base image ISO."
  default     = "sha256:8fde79cfc6b20a696200fc5c15219cf6d721e8feb367e9e0e33a79d1cb68fa83"
}

variable "proxmox_host" {
  type        = string
  description = "Hostname (and port) used to connect to Proxmox"
  default     = "pve.lan.qidux.com:8006"
}

# `just create-vm-template` sets both from TF_VAR_proxmox_api_token in .env,
# the terraform@pve token OpenTofu also uses.
variable "proxmox_username" {
  type        = string
  description = "API token ID, <user>@<realm>!<token name>."
}

variable "proxmox_token" {
  type        = string
  description = "API token secret."
  sensitive   = true
}

variable "proxmox_node" {
  type        = string
  description = "Node to build the image on."
  default     = "pve"
}
