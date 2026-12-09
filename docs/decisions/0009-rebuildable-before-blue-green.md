# 0009: Make the cluster rebuildable before choosing how to replace it

**Date:** 2026-12-09

Supersedes the plan to build the green cluster in [ADR 0004](./0004-retire-nomad-before-green-cluster.md).

## Context

The plan in [ADR 0004](./0004-retire-nomad-before-green-cluster.md) and epic
#19 is to build a green cluster next to the current one, move the apps, then
delete the old cluster. A second cluster needs about 16 GB more RAM. The
[Proxmox host](../systems/proxmox.md#capacity) has 32 GB, about 10 GB
available, and is already using swap. More RAM is too expensive for now.

No workload is critical. Downtime is annoying but acceptable, and the app
data can be restored from backups or rebuilt.

## Decision

* First make the cluster rebuildable on the host as it is: one-pass bootstrap
  (#19), app data on the `proxmox` StorageClass (#18), and a tested restore
  of an app volume (#17).
* Then choose how to replace the current cluster. Use blue/green if the host
  has RAM for a second cluster by then. If not, change the current cluster in
  place, or tear it down and rebuild it, with downtime.

## Consequences

* Moving app data to the `proxmox` StorageClass doesn't wait for a cutover.
  It happens on the current cluster.
* Restore testing is part of making the cluster rebuildable, not part of the
  cutover.
* The acceptance build (#26) can't assume there's room for a second cluster.
* Choices that the green cluster was to settle, such as the datastore and the
  control-plane taint (#39), may have to be applied to the current cluster
  instead.
