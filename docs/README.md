# Documentation

Start here. Each section has its own index.

| Section | Use it when |
|---------|-------------|
| [Runbooks](./runbooks/README.md) | An alert fired or something is broken and you need steps to fix it. |
| [Decisions](./decisions/README.md) | You want to know why something is set up the way it is. |
| [Inventory](./inventory/README.md) | You want to know what hardware and services exist, where they are, and their history. Start with [services](./inventory/services.md) for what runs where and what's backed up. |
| [Systems](./systems/) | You need facts about a system: hardware, layout, quirks, past incidents. Currently: [TrueNAS](./systems/truenas.md), [Proxmox](./systems/proxmox.md), [Kubernetes](./systems/kubernetes.md), [Nomad, Consul and Vault](./systems/nomad.md). |

## Roadmap

Planned work is tracked as GitHub issues, grouped into
[milestones](https://github.com/cdriehuys/home-network/milestones) and epics
(issues labeled [`epic`](https://github.com/cdriehuys/home-network/issues?q=is%3Aissue+label%3Aepic)).
When a piece of work is done, its result goes in the docs here.

## Docs that live next to code

These explain how to run the code in their directory.

* [Metal](../metal/README.md): bare-metal hosts, Proxmox API auth. The full Proxmox rebuild order is on the [systems page](./systems/proxmox.md#bootstrap-from-bare-metal).
  * [Packer](../metal/packer/README.md): VM templates
* [Provisioning](../provisioning/README.md): Ansible for the DNS and Nomad hosts
* [Vault](../vault/README.md): Vault and the Nomad token. Facts about the stack are on the [systems page](./systems/nomad.md).

## Scripts

Run these through `just` (`just --list`). All are read-only on the host they target.

* `just nas-report`: one-shot TrueNAS disk diagnostics ([script](../scripts/truenas-disk-report.sh)).
* `just pve-report`: one-shot Proxmox host facts for the [systems page](./systems/proxmox.md) ([script](../scripts/proxmox-host-report.sh)).
* `just k8s-report`: one-shot k3s cluster facts for the [systems page](./systems/kubernetes.md) ([script](../scripts/k8s-cluster-report.sh)). Reads `platform/.kubeconfig`.
* `just nomad-report`: one-shot Nomad, Consul and Vault facts for the [systems page](./systems/nomad.md) ([script](../scripts/nomad-report.sh)).
* `just nas-snapshot`: regenerate the [disk inventory](./inventory/truenas-disks.md) and check it against [drives.csv](./inventory/drives.csv).

## Adding docs

* Is it a fix for an alert or symptom? Add a runbook ([template](./runbooks/_template.md)).
* Is it a choice you might later wonder about? Add a decision.
* Is it a fact about a system (hardware, layout, quirks, past incidents)? Add it to `systems/`.
* Does it explain how to run code in one directory? Put it in that directory's README.
* None of these? Add a new section folder here when the first doc for it
  shows up, and link it in the table above.

## To migrate

* The root README's "Troubleshooting → External DNS Failures" note could become a runbook.
