# 0007: Use Proxmox CSI for app volumes

**Date:** 2026-12-09

## Context

App config volumes use k3s `local-path`, so each pod is pinned to the node
that holds its data, and no node can be drained (epic #14). NFS isn't an
option: sqlite apps broke on it. Two block-storage drivers were tried on the
live cluster, each with a copy of sonarr (sqlite) on a 1 Gi volume (#15):

* **[Proxmox CSI](https://github.com/sergelogvinov/proxmox-csi-plugin)**
  v0.23.0 (chart 0.5.17): a disk on `local-lvm`, hot-plugged into whichever
  VM runs the pod.
* **[democratic-csi](https://github.com/democratic-csi/democratic-csi)**
  chart 0.15.1, driver `freenas-iscsi`: a zvol on TrueNAS, served over iSCSI.
  On TrueNAS CORE this driver needs SSH (a user with sudo) as well as an API
  key. The API-only driver is SCALE-only.

Each test seeded a setting, used `kubectl drain --pod-selector` to evict the
pod, then checked that the setting was still there and that the database
passed `PRAGMA integrity_check`. During the drains, no other pod on the
cluster stopped running.

| Check | Proxmox CSI | democratic-csi |
|-------|-------------|----------------|
| Drain: pod back on another node with its data | Pass, 28 s (`k8s-server` → `k8s-agent-3`). The disk moved from VM 114 to VM 115. | Pass, 15 s (`k8s-agent-3` → `k8s-agent-2`). The iSCSI session moved with it. |
| In the nightly Proxmox backup | Only with the StorageClass parameter `backup: "true"`. The default sets `backup=0`, and `vzdump` logs `exclude disk … (backup=no)`. With the parameter, `vzdump` included the disk under its `vm-9999-pvc-…` name. | No. The zvol isn't a VM disk, so `vzdump` never sees it. It isn't a file under `/mnt` either, so the NAS's Backblaze file sync skips it, and the NAS has no ZFS snapshot task. |

## Decision

* Use **Proxmox CSI** on `local-lvm` for app volumes, with `backup: "true"`
  on the StorageClass so the nightly backup covers them.
* Don't use democratic-csi. It works, and its volumes would survive two disk
  failures on RAIDZ2, but they would have no backup at all. The NAS's
  Backblaze task is a Cloud Sync, which copies files under `/mnt`, and a
  zvol is a block device, not a file. Getting it off-site would need a ZFS
  snapshot task plus a `zfs send` job that writes files for the sync, or a
  backup tool in the cluster. It would also make every app lose its disk
  whenever the NAS is down, need an SSH user with sudo on the NAS, and add
  `open-iscsi` to the nodes.

## Consequences

* For #16 to set up:
  * A Proxmox user `kubernetes-csi@pve` with role `CSI` (`VM.Audit
    VM.Config.Disk Datastore.Allocate Datastore.AllocateSpace
    Datastore.Audit`) on `/`, and a token with privilege separation that has
    the same ACL.
  * Labels on every node: `topology.kubernetes.io/region` set to the region
    name in the plugin config, and `topology.kubernetes.io/zone=pve`. The
    plugin rejects volumes on `local-lvm` without the zone label.
  * VMs must keep a VirtIO SCSI controller. `metal/` already uses
    `virtio-scsi-single`.
* App data is on the same single NVMe as everything else on the host, with no
  redundancy. #14 accepts that. If the NVMe fails, the host is rebuilt anyway,
  and app volumes lose the changes made since the last nightly backup. A
  mirrored second NVMe would remove that risk for the whole host.
* A disk is backed up with whichever VM it's attached to at 02:14, so a
  volume's backup can be in a different VM's archive each night. The `vzdump`
  log names the volume (`pvc-<uid>`). A volume whose pod isn't running at
  02:14 isn't backed up that night.
* Don't restore a whole VM to recover a volume. A restore creates new disks
  named `vm-<vmid>-disk-N`, so the PV, which points at `vm-9999-pvc-<uid>`,
  doesn't find the restored data. It would also roll back that node's OS and
  k3s. The plugin's docs call `backup` dangerous for this reason. Instead,
  restore the backup to a spare VM ID (or `vma extract` the one disk), scale
  the app to 0, then rename the restored disk to the original name or copy
  the files across. #17 tests this and writes it up as a runbook.
