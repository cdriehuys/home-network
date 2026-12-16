# Documentation

Start here. Each section has its own index.

| Section | Use it when |
|---------|-------------|
| [Runbooks](./runbooks/README.md) | An alert fired or something is broken and you need steps to fix it, or you need steps for a routine task. |
| [Decisions](./decisions/README.md) | You want to know why something is set up the way it is. |
| [Inventory](./inventory/README.md) | You want to know what hardware and services exist, where they are, and their history. Start with [services](./inventory/services.md) for the network, the hosts, what runs where and what's backed up. |
| [Systems](./systems/) | You need facts about a system: hardware, layout, quirks, past incidents. Currently: [TrueNAS](./systems/truenas.md), [Proxmox](./systems/proxmox.md), [Kubernetes](./systems/kubernetes.md), [Home Assistant and Z-Wave](./systems/home-assistant.md), [Plex](./systems/plex.md), [Backblaze B2](./systems/backblaze-b2.md), [healthchecks.io](./systems/healthchecks.md) (alerts). |
| [History](./history/README.md) | You want the story of how the setup got here: the Nomad era and the Kubernetes era. |

## Roadmap

Planned work is tracked as GitHub issues, grouped into
[milestones](https://github.com/cdriehuys/home-network/milestones) and epics
(issues labeled [`epic`](https://github.com/cdriehuys/home-network/issues?q=is%3Aissue+label%3Aepic)).
When a piece of work is done, its result goes in the docs here.

Renovate's [Dependency Dashboard](https://github.com/cdriehuys/home-network/issues?q=is%3Aissue+is%3Aopen+%22Dependency+Dashboard%22)
lists every pinned version and the updates waiting for it
([ADR 0018](./decisions/0018-renovate-for-dependency-updates.md)).

## Docs that live next to code

These explain how to run the code in their directory.

* [Metal](../metal/README.md): bare-metal hosts, Proxmox API auth. The full Proxmox rebuild order is on the [systems page](./systems/proxmox.md#bootstrap-from-bare-metal).
  * [Packer](../metal/packer/README.md): VM templates
* [Provisioning](../provisioning/README.md): Ansible for the DNS Pis and the mirror kiosk

## Scripts

Run these through `just` (`just --list`). All are read-only on the host they target, except `k8s-prune-volumes --delete` and `b2-state-bucket --apply` or `--replace-key`.

* `just nas-report`: one-shot TrueNAS disk diagnostics ([script](../scripts/truenas-disk-report.sh)).
* `just pve-report`: one-shot Proxmox host facts for the [systems page](./systems/proxmox.md) ([script](../scripts/proxmox-host-report.sh)).
* `just k8s-report`: one-shot k3s cluster facts for the [systems page](./systems/kubernetes.md) ([script](../scripts/k8s-cluster-report.sh)). Reads the kubeconfig of the instance in `TF_WORKSPACE`, or `platform/.kubeconfig` when it is unset.
* `just k8s-prune-volumes [--delete]`: list Proxmox CSI volumes nothing uses, and optionally delete them ([script](../scripts/prune-pvc-disks.sh), [runbook](./runbooks/k8s-prune-unused-volumes.md)).
* `just b2-state-bucket [--apply | --replace-key | --test-key]`: check the B2 bucket and key for OpenTofu state against the expected settings, or create or fix them, asking first ([script](../scripts/b2-state-bucket.py), [runbook](./runbooks/b2-create-state-bucket.md)).
* `just nas-snapshot`: regenerate the [disk inventory](./inventory/truenas-disks.md) and check it against [drives.csv](./inventory/drives.csv).

## Adding docs

* Is it a fix for an alert or symptom? Add a runbook ([template](./runbooks/_template.md)).
* Is it steps for a task done now and then? Add a task runbook ([template](./runbooks/_task-template.md)).
* Is it a choice you might later wonder about? Add a decision.
* Is it a fact about a system (hardware, layout, quirks, past incidents)? Add it to `systems/`.
* Reference docs describe how things are now. Don't write about what was
  removed or how things used to be: git history has that
  ([ADR 0006](./decisions/0006-reference-docs-describe-the-present.md)).
  The story of a whole era of the setup goes in [history](./history/README.md).
* Does it explain how to run code in one directory? Put it in that directory's README.
* None of these? Add a new section folder here when the first doc for it
  shows up, and link it in the table above.
