# Metal Provisioning

These steps encompass the provisioning steps performed on the bare-metal hosts
to configure them for running application workloads.

For what the Proxmox host needs before any of this works, and the full rebuild
order, see the [Proxmox systems page](../docs/systems/proxmox.md).

## Shell Provisioning

In order to connect to the hosts for provisioning, Ansible expects there to be a
provisioning account with passwordless `sudo` access that accepts the
provisioning key for authentication.

### Debian

```shell
apt update
apt install sudo

# Allow passwordless sudo either for the `provisioning` user or its group.
visudo

# Create the provisioning user
adduser --comment "" --disabled-password provisioning
usermod -aG sudo provisioning

# Add the authorized SSH key for the new user. The key can be obtained locally
# with `just give-me-the-public-key`.
mkdir ~provisioning/.ssh
echo "<public key>" > ~provisioning/.ssh/authorized_keys

chmod -R provisioning:provisioning ~provisioning/.ssh
chmod 700 ~provisioning/.ssh
chmod 600 ~provisioning/.ssh/authorized_keys
```

## Proxmox Authentication

Proxmox provisioning is performed through OpenTofu. In order to authenticate
with Proxmox, a provisioning user must be created. This can be done through the
UI, or through the following shell commands (excerpted from [the Terraform
provider][terraform-proxmox]):

```shell
pveum user add terraform@pve
pveum role add Terraform -privs "Datastore.Allocate Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit Pool.Allocate Sys.Audit Sys.Console Sys.Modify SDN.Use VM.Allocate VM.Audit VM.Clone VM.Config.CDROM VM.Config.Cloudinit VM.Config.CPU VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Console VM.Migrate VM.Monitor VM.PowerMgmt User.Modify Mapping.Audit Mapping.Modify Mapping.Use Realm.AllocateUser Permissions.Modify"
pveum aclmod / -user terraform@pve -role Terraform
pveum user token add terraform@pve provider --privsep=0
```

The `Mapping.*` privileges are for the Z-Wave stick's USB mapping. A role made
before they were added needs them appended:

```shell
pveum role modify Terraform -privs "Mapping.Audit Mapping.Modify Mapping.Use" -append 1
```

`Realm.AllocateUser` and `Permissions.Modify` let OpenTofu create the Proxmox
CSI plugin's user, token and ACLs ([csi.tf](./csi.tf)). A role made before they
were added needs them appended:

```shell
pveum role modify Terraform -privs "Realm.AllocateUser Permissions.Modify" -append 1
```

`VM.Console` lets Packer type the installer's boot command
(`just create-vm-template`). A role made before it was added needs it
appended:

```shell
pveum role modify Terraform -privs "VM.Console" -append 1
```

`pveum user token add` prints the token's secret. Put the token in `.env` at the
repository root (see [.env.example](../.env.example)):

```shell
TF_VAR_proxmox_api_token=terraform@pve!provider=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
```

OpenTofu reads it as `proxmox_api_token`, and `just create-vm-template` passes
it to Packer.

[terraform-proxmox]: https://registry.terraform.io/providers/bpg/proxmox/latest/docs#api-token-authentication
