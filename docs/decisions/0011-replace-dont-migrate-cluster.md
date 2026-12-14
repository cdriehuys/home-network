# 0011: Replace the cluster instead of migrating its Terraform Cloud state; how it's upgraded

**Date:** 2026-12-10

**Superseded by:** [ADR 0012](./0012-argocd-app-of-apps.md), for moving `apps/` to the `s3` backend.

**Superseded by:** [ADR 0016](./0016-pet-named-instances-stable-apps-domain.md), for building the replacement into the `default` workspaces.

## Context

* Production's `metal`, `platform` and `apps` state is in Terraform Cloud,
  which is unreachable, with no date for a fix. #49 can't move the state
  until it's back. The other choice is to `tofu import` every VM, Proxmox
  user, Helm release and Argo CD app into new state, and to import or
  replace the VM provisioning key. That's a lot of work for a cluster that is
  going to be replaced anyway: it runs k3s `v1.32.1+k3s1` (#13), and its
  datastore and control plane are still to be decided (#39).
* App data doesn't live in the cluster. Config volumes are Proxmox CSI
  disks named `vm-9999-pvc-<uid>`, kept by `Retain`
  ([ADR 0007](./0007-block-storage-csi.md)). NAS data is in static PVs.
  Another cluster on the same host can attach the same disks to
  hand-written static PVs. #17 tests that and writes it up.
* The host doesn't have the RAM for two full clusters
  ([ADR 0009](./0009-rebuildable-before-blue-green.md)).
* The cluster has one server, with a SQLite datastore. A new server VM
  starts a new cluster. The Z-Wave stick is passed through to one agent.
* Every VM clones the newest Packer template, which is looked up at plan
  time ([vm.tf](https://github.com/cdriehuys/home-network/blob/fd639fa/metal/modules/debian-vm/vm.tf)). A new template makes
  OpenTofu plan to replace every VM at once.

## Decision

**State.** Don't migrate or import production's state.

* Build the replacement cluster into the empty `default` workspaces of
  `metal/` and `platform/` in B2. `apps/` moves to the `s3` backend in that
  build.
* Leave the current cluster's state in Terraform Cloud, and don't run
  `metal`, `platform` or `apps` against it. App changes still reach it
  through Argo CD, which syncs from `HEAD`. Anything else is changed by hand
  with `kubectl`.
* At cutover (#27), scale each app to 0 on the old cluster, then attach its
  disks on the new one with the #17 runbook. Delete the old VMs in Proxmox
  by hand, since no state can destroy them. Their CSI disks survive because
  they're `vm-9999-*`, but scale the apps to 0 first so the disks are
  detached. After that, delete the Terraform Cloud workspaces.
* Rebuild in place with downtime, or swap gradually (drain and delete old
  agents to make room for new nodes, and move apps a few at a time), as
  [ADR 0009](./0009-rebuildable-before-blue-green.md) allows. #27 chooses.

**Upgrades.** Choose by how big the change is:

| Change | How |
|--------|-----|
| k3s patch release, or one minor version | In place, one node at a time: bump `k3s_version` and run it on the server first, then the agents. The server goes up one minor version at a time. Agents may be up to three minor versions behind it. |
| OS package updates | In place, one node at a time, draining each first. |
| New template or OS release, on an agent | Replace that agent: drain it, `tofu apply -replace` that one VM, and let it rejoin. Proxmox CSI moves its disks with the pods. Replacing the Z-Wave agent means moving `zwave_vm`, and zwave-js is down meanwhile. |
| New template or OS release on the server, k3s several minor versions behind, or a datastore change | Build a new cluster with the one-pass bootstrap (#26), then move the apps the way the cutover does. |

## Consequences

* #49 no longer moves state. It waits for the cutover (#27) and then
  removes Terraform Cloud: `apps/` on `s3`, no `terraform` in the
  devcontainer, workspaces deleted.
* Until the cutover, `metal`, `platform` and `apps` can't change the
  current cluster. If it breaks in a way `kubectl` can't fix, the fix is
  the cutover.
* The #17 runbook is part of every cluster replacement, not only disaster
  recovery. It's worth scripting once it works.
* Replacing one node needs `metal/` to stop replacing every VM when a new
  template appears, for example with `ignore_changes = [clone]`, and to
  pick a node's template on purpose.
* Changes to the server or the datastore mean replacing the whole cluster.
  Making that a rolling upgrade would take three servers on embedded etcd
  (#39), which the host's RAM doesn't allow today.
