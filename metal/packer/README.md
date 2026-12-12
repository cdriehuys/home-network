# Packer

Packer is used to produce VM templates for Proxmox.

This configuration is heavily inspired by
[jacaudi's work][jacaudi-packer-template] on Debian 11 templates. The major
differences from that project are:
* The `preseed.cfg` file for Debian is based on
  [the Bookworm example][debian-preseed-example]
* `cloud.cfg` has been updated based on breaking changes and new deprecations in
  newer `cloud-init` versions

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

[debian-preseed-example]: https://www.debian.org/releases/bookworm/example-preseed.txt
[jacaudi-packer-template]: https://github.com/jacaudi/packer-template-debian-11
