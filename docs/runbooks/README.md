# Runbooks

One runbook per alert, symptom or task ([ADR 0008](../decisions/0008-runbooks-for-tasks.md)).
Find what you're seeing or what you need to do, then follow the link.

## Alerts and symptoms

| Alert / symptom | Source | Runbook |
|-----------------|--------|---------|
| Pool `Primary` state is DEGRADED | TrueNAS email | [TrueNAS pool degraded](./truenas-pool-degraded.md) |
| READ/WRITE errors or FAULTED disks, SMART clean | `zpool status` | [TrueNAS disk errors, SMART clean](./truenas-disk-errors-smart-clean.md) |
| Outside names fail to resolve, LAN names still work | Failing services | [DNS: external lookups fail](./dns-external-lookups-fail.md) |
| `kubectl` gets `Unauthorized` | `kubectl`, `just` recipes | [Kubernetes: kubectl gets Unauthorized](./k8s-unauthorized.md) |
| `<instance>-<instance>-server-k3s-compaction` is down | healthchecks.io email | [Kubernetes: datastore compaction behind](./k8s-compaction-behind.md) |
| `<instance>-<host>-k3s-cert-renew` is down | healthchecks.io email | [Kubernetes: certificate renewal failed](./k8s-cert-renew-failed.md) |

## Tasks

| Task | When | Runbook |
|------|------|---------|
| Move a volume to the `proxmox` StorageClass | An app's PVC is on `local-path` or another class | [Kubernetes: move a volume to proxmox](./k8s-move-volume-to-proxmox.md) |
| Create or check the OpenTofu state bucket and key | Setting up OpenTofu state, a leaked key, or `just b2-state-bucket` reports errors | [B2: create the state bucket and key](./b2-create-state-bucket.md) |
| Restore an earlier OpenTofu state version | A stack's state is wrong or lost | [OpenTofu: restore a state version](./tofu-restore-state-version.md) |
| Bring up or tear down a cluster instance | Testing `metal/` or `platform/` changes next to the live cluster, or building its replacement | [Kubernetes: throwaway instance](./k8s-throwaway-instance.md) |
| Prune unused Kubernetes volumes | After removing an app with a volume, or `local-lvm` filling up | [Kubernetes: prune unused volumes](./k8s-prune-unused-volumes.md) |
| Restore a volume from the nightly backup | An app's data on a `proxmox` volume is lost or broken | [Kubernetes: restore a volume from backup](./k8s-restore-volume-from-backup.md) |
| Attach a kept volume on a new cluster | Rebuilding or replacing the cluster; moving an app to it | [Kubernetes: attach a kept volume](./k8s-attach-kept-volume.md) |
| Update OS packages and reboot the k3s nodes | Monthly, or after a kernel security advisory | [Kubernetes: OS updates](./k8s-os-update.md) |
| Shrink the k3s datastore | `state.db` is much larger than its live rows in `just k8s-report` | [Kubernetes: shrink the datastore](./k8s-vacuum-datastore.md) |
| Build a VM template | Rebuilding the Proxmox host, or a new Debian release | [Proxmox: build a VM template](./proxmox-build-vm-template.md) |
| Move an agent to a new VM template | After `just create-vm-template` or a new Debian release | [Kubernetes: replace an agent](./k8s-replace-agent.md) |
| Apply a dependency update | Renovate opens a PR, weekly | [Renovate: apply an update PR](./renovate-update-pr.md) |
| Upgrade k3s | Renovate bumps `k3s_version` | [Kubernetes: upgrade k3s](./k8s-upgrade-k3s.md) |
| Delete VM templates no instance uses | After moving an instance to a new template, or test builds | [Proxmox: delete unused VM templates](./proxmox-prune-vm-templates.md) |

## Writing a runbook

* For an alert or symptom, copy [`_template.md`](./_template.md) to
  `<system>-<condition>.md`. For a task, copy
  [`_task-template.md`](./_task-template.md) to `<system>-<task>.md`.
* Keep it short and specific to one problem or task. Link to background
  material instead of copying it into the runbook.
* Add a row to the matching table above.
