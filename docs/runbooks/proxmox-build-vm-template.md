# Proxmox: build a VM template

**When:** the host has no template for `vm_template` to name, for example
after a rebuild, or a new template should reach the cluster (a Debian point
release, a change in [metal/packer/](../../metal/packer/)). For a new Debian
release, first set `iso_url` and `iso_checksum` in
[debian.variables.pkr.hcl](../../metal/packer/debian.variables.pkr.hcl): the
ISO under `cdimage/release/<version>/amd64/iso-cd/`, and its line in
`SHA256SUMS` next to it. Existing VMs don't change: see [how VMs are built](../systems/proxmox.md#how-vms-are-built).

## Before you start

* `.env` has `TF_VAR_proxmox_api_token`, the `terraform@pve` token in the
  form `terraform@pve!provider=<secret>`
  ([.env.example](../../.env.example)). Packer and OpenTofu both use it. If
  the token doesn't exist yet, make it as in
  [metal/README.md](../../metal/README.md#proxmox-authentication).
* The host can reach TCP 8100 on the machine running Packer, which serves
  the preseed. The devcontainer runs on the host network, so only the
  workstation's firewall matters.
* The host has 2 GB of RAM free for the build VM.

## Steps

1. `just create-vm-template`. The build takes a while: the Debian installer
   runs, then the [Ansible baseline](../../metal/packer/ansible/debian_config.yml).
   The new template's name is in the last lines of the output:
   `debian-<version>-amd64-netinst-<date>T<time>`. To list every VM and
   template on the host: `ssh root@pve.lan.qidux.com qm list`.
2. To use it, set `vm_template` to that name in `metal/<instance>.tfvars`
   for an existing instance. For new instances, set the default in
   [metal/vars.tf](../../metal/vars.tf): `just new-instance` copies it.
3. Existing agents keep their old template until they're replaced one at a
   time ([Kubernetes: replace an agent](./k8s-replace-agent.md)). New VMs
   use the new template.

## Verify

* `just pve-vm <template name>` shows `template: 1` and
  `tags: debian_<major>;template`.
* `just tofu metal plan` (with the instance's `-var-file`) shows no changes
  to existing VMs.

## If something goes wrong

* **"Set TF_VAR_proxmox_api_token in .env":** add it, as in "Before you
  start".
* **401 or "permission check failed":** the token is wrong or its role lacks
  a privilege. Compare the `Terraform` role with the list in
  [metal/README.md](../../metal/README.md#proxmox-authentication)
  (`ssh root@pve.lan.qidux.com pveum role list`).
* **Both ISO downloads fail with 404:** the build tries the release under
  `cdimage/release/` and then `cdimage/archive/`. If neither has it, the
  version in `iso_url` is wrong: compare it with
  <https://cdimage.debian.org/cdimage/archive/>.
* **The build hangs at the installer's boot or waiting for SSH:** the build
  VM can't reach the preseed on port 8100. Open the VM's console in the
  Proxmox UI to see where it stopped, and check the firewall on the
  workstation. Packer deletes the VM when the build fails.
