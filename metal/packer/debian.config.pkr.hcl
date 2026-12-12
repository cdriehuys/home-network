packer {
  required_plugins {
    ansible = {
      version = "1.1.6"
      source  = "github.com/hashicorp/ansible"
    }

    proxmox = {
      version = "1.2.4"
      source  = "github.com/hashicorp/proxmox"
    }
  }
}
