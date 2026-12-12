# Packer

Packer builds the Debian VM template that every k3s VM is cloned from. It
started from [jacaudi's Debian 11 templates][jacaudi-packer-template].

* **Release:** set by `iso_url` and `iso_checksum` in
  [debian.variables.pkr.hcl](./debian.variables.pkr.hcl). The URL is a point
  release's own directory under `cdimage/release/`. The build also tries the
  same file under `cdimage/archive/`, where Debian moves it after the next
  point release. The Debian major version in the tag (`debian_13;template`)
  and the description comes from the ISO's file name, so a new release only
  changes those two values.
* **Installer:** [http/preseed.cfg](./http/preseed.cfg), based on
  [the trixie example][debian-preseed-example]. `/boot` and `/`, no swap.
* **Baseline:** [ansible/debian_config.yml](./ansible/debian_config.yml)
  installs cloud-init, unattended-upgrades and a few tools. The preseed
  installs `qemu-guest-agent` and `resolvconf`. Clones get their DNS
  servers from Proxmox's cloud-init settings, and ifupdown applies them to
  `/etc/resolv.conf` only through `resolvconf`.
* **cloud-init:** [http/90-homelab.cfg](./http/90-homelab.cfg) goes in
  `/etc/cloud/cloud.cfg.d/`, on top of the distro's own `cloud.cfg`. It
  turns off root login, upgrades packages on first boot, and sets SSH to
  keys only. [http/99-pve.cfg](./http/99-pve.cfg) reads Proxmox's
  cloud-init drive.

## Configuration

Packer logs in with the `terraform@pve` API token that OpenTofu uses
([metal/README.md](../README.md#proxmox-authentication)). Put it in `.env` at
the repository root as `TF_VAR_proxmox_api_token` (see
[.env.example](../../.env.example)). `just create-vm-template` splits it into
`PKR_VAR_proxmox_username` and `PKR_VAR_proxmox_token`. The host defaults to
`pve.lan.qidux.com:8006`.

## Execution

From the repository root:

```shell
just create-vm-template
```

The whole procedure, including using the new template, is in the runbook
[Proxmox: build a VM template](../../docs/runbooks/proxmox-build-vm-template.md).

## Packer HTTP Server Connection

During the build, Packer spins up an HTTP server which the build container can
access. This is useful for providing preseed files from the repository. Ensuring
that this server is accessible from Proxmox is crucial to successfully building
the template.

[debian-preseed-example]: https://www.debian.org/releases/trixie/example-preseed.txt
[jacaudi-packer-template]: https://github.com/jacaudi/packer-template-debian-11
