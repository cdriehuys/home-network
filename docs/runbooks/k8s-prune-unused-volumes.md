# Kubernetes: prune unused volumes

**When:** after removing an app or a PVC whose data you don't need, or when
`local-lvm` is filling up ([Proxmox storage](../systems/proxmox.md#storage)).
No schedule: leftovers are usually small.

The `proxmox` StorageClass is `Retain`. Removing a PVC (or the app that owns
it) leaves its PV `Released` and its disk on the Proxmox host, detached. That's
the safety net against a mistaken removal ([Proxmox CSI](../systems/kubernetes.md#proxmox-csi)).

## Before you start

* A detached disk isn't in any backup. Once you delete it, its data is gone.
* If the volume might be wanted again, keep it, or get it back first (see
  below).
* Have the cluster's kubeconfig working (`TF_WORKSPACE` set to the instance, or unset for the cluster from before instances), and root SSH to `pve.lan.qidux.com`.

## Steps

1. List the leftovers. This changes nothing:

   ```shell
   just k8s-prune-volumes
   ```

   * **Released PVs:** the PVC is gone; the PV and disk remain. The line shows
     which PVC it was (`was <namespace>/<name>`).
   * **Orphan disks:** a `vm-9999-pvc-*` disk with no PV at all.

   A disk still named in a VM config is never listed. After a pod stops,
   Kubernetes takes about 20 s to detach its disk, so a just-removed volume
   may show only on the next run.
2. Delete them, answering `y` for each one you're sure about:

   ```shell
   just k8s-prune-volumes --delete
   ```

   For a Released PV it deletes the PV, then runs `pvesm free` on the disk.
   For an orphan disk it runs only `pvesm free`. Anything else keeps it.

### Getting a Released volume back instead

1. Clear its old claim so it can bind again:

   ```shell
   kubectl patch pv <pv> --type json -p '[{"op":"remove","path":"/spec/claimRef"}]'
   ```

2. Give the app's PVC `volumeName: <pv>` and the same size and StorageClass.

### Next time: remove an app and its data in one go

Before removing the app, switch its PV to `Delete`. Removing the PVC then
deletes the PV and the disk, and there's nothing left to prune:

```shell
kubectl patch pv <pv> -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
```

## Verify

* `just k8s-prune-volumes` reports `0` Released PVs and `0` orphan disks
  (or only the ones you kept).
* On the host, `pvesm list local-lvm | grep pvc` shows only disks of PVs that
  `kubectl get pv` lists as `Bound`.

## If something goes wrong

* **`pvesm free` fails after the PV was deleted:** the disk is now an orphan.
  Run `just k8s-prune-volumes` again to see it, and check it isn't in a VM
  config: `grep <volid> /etc/pve/qemu-server/*.conf` on the host. If it is,
  the plugin still thinks it's attached: look for a `VolumeAttachment` with
  `kubectl get volumeattachments`.
* **A disk you need was deleted:** it's only recoverable from a backup taken
  while it was still attached. Restore it as described in
  [ADR 0007](../decisions/0007-block-storage-csi.md#consequences) (#17).
