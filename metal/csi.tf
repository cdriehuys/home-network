# Proxmox API access for the Proxmox CSI plugin, which platform/ installs.
# The plugin creates disks on local-lvm and hot-plugs them into whichever VM
# runs the pod. See docs/decisions/0007-block-storage-csi.md.
#
# Creating users and ACLs needs Realm.AllocateUser and Permissions.Modify on
# the Terraform role (metal/README.md#proxmox-authentication).

# Role and user names are global on the host, so instances other than
# production add their name.
locals {
  csi_suffix = local.instance == "production" ? "" : "-${local.instance}"
}

resource "proxmox_virtual_environment_role" "csi" {
  role_id = "CSI${local.csi_suffix}"

  privileges = [
    "Datastore.Allocate",
    "Datastore.AllocateSpace",
    "Datastore.Audit",
    "VM.Audit",
    "VM.Config.Disk",
  ]
}

resource "proxmox_virtual_environment_user" "csi" {
  user_id = "kubernetes-csi${local.csi_suffix}@pve"
  comment = "Proxmox CSI plugin (platform/). Managed by Terraform."

  # The user's ACL lives here, not in a separate proxmox_virtual_environment_acl:
  # the user resource reads every ACL for the user and would remove one it
  # doesn't declare.
  acl {
    path      = "/"
    propagate = true
    role_id   = proxmox_virtual_environment_role.csi.role_id
  }
}

resource "proxmox_virtual_environment_user_token" "csi" {
  user_id               = proxmox_virtual_environment_user.csi.user_id
  token_name            = "csi${local.csi_suffix}"
  privileges_separation = true
  comment               = "Proxmox CSI plugin. Managed by Terraform."
}

# With privilege separation, the token gets only what both the user and the
# token are granted, so it needs the role too.
resource "proxmox_virtual_environment_acl" "csi_token" {
  path      = "/"
  role_id   = proxmox_virtual_environment_role.csi.role_id
  token_id  = proxmox_virtual_environment_user_token.csi.id
  propagate = true
}

output "csi_token" {
  description = "Proxmox API token for the CSI plugin. Read by platform/."
  sensitive   = true
  value = {
    id = proxmox_virtual_environment_user_token.csi.id
    # The provider may return "<id>=<secret>"; keep only the secret.
    secret = regex("[^=]*$", proxmox_virtual_environment_user_token.csi.value)
  }
}
