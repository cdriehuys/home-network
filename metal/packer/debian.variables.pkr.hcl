# A point release's own directory, never current/. When the next point
# release comes out, Debian moves this one to cdimage/archive/, which the
# build tries second. To move to a new release, change both the URL and the
# checksum (from SHA256SUMS next to the ISO). Renovate opens a PR for the URL;
# the checksum is still by hand (ADR 0018).
variable "iso_url" {
  type        = string
  description = "URL of the Debian netinst ISO, under cdimage/release/<version>/."
  default     = "https://cdimage.debian.org/cdimage/release/13.8.0/amd64/iso-cd/debian-13.8.0-amd64-netinst.iso"
}

variable "iso_checksum" {
  type        = string
  description = "Checksum for the base image ISO."
  default     = "sha256:3770c7a54890f7574a68a8b402e553806a81d6bccfb379554caad3a9a857931e"
}

locals {
  # "13" from debian-13.8.0-amd64-netinst.iso. Used in the tag and description.
  debian_major = regex("^debian-([0-9]+)\\.", basename(var.iso_url))[0]
  iso_urls     = [var.iso_url, replace(var.iso_url, "/cdimage/release/", "/cdimage/archive/")]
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
