# Kubernetes: restore a volume from the nightly backup

**When:** an app's data on a `proxmox` volume is lost or broken, and last
night's (or an older) copy is good. Once per volume.

The nightly backup has each CSI disk inside the archive of whichever VM had it
at 02:14 ([ADR 0007](../decisions/0007-block-storage-csi.md)). Don't restore
that VM: that rolls back a node, and the restored disk gets a name the PV
doesn't know. Instead, restore the archive to a spare VM ID and rename the one
disk into place under its old name. The PV and PVC don't change.

## Before you start

* The app is down from step 3 until step 6, a few minutes. Step 2 takes about
  2 minutes for a k8s node's archive. Do it before stopping the app.
* Have the cluster's kubeconfig working (`TF_WORKSPACE` set to the instance, or unset for the cluster from before instances) and root SSH to `pve.lan.qidux.com`.
* Note the disk: `kubectl -n <namespace> get pvc <pvc> -o jsonpath='{.spec.volumeName}'`
  gives `pvc-<uid>`, and the disk is `vm-9999-pvc-<uid>`.
* The restore writes every disk of that VM to `local-lvm`, about 40 GB for a
  k8s node. Check `lvs pve` has room in `data`.
* Anything written to the volume since the backup is lost. Step 5 keeps the
  current disk as `…-old` until you're done.

## Steps

1. On the host, find the archive. The `.log` next to each archive lists the
   disks it holds:

   ```shell
   grep -l "vm-9999-pvc-<uid>" /mnt/pve/nas/dump/vzdump-qemu-*.log
   grep "include disk" /mnt/pve/nas/dump/vzdump-qemu-<vmid>-<date>.log
   ```

   Note the archive (`.vma.zst` with the same name) and the disk's slot, such
   as `scsi1`.
2. Restore it to an unused VM ID (check `ls /etc/pve/qemu-server/`). Don't
   start it:

   ```shell
   qmrestore /mnt/pve/nas/dump/vzdump-qemu-<vmid>-<date>.vma.zst <spare> --storage local-lvm --unique 1
   grep "^<slot>:" /etc/pve/qemu-server/<spare>.conf   # local-lvm:vm-<spare>-disk-N
   ```

3. Stop the app. Turn off its Argo CD auto-sync first, or self-heal starts it
   again:

   ```shell
   kubectl -n argocd patch application <argo-app> --type json \
     -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'
   kubectl -n <namespace> scale deploy <deployment> --replicas=0
   ```

4. Wait until no VM has the disk, about 20 seconds after the pod stops. This
   prints nothing once it's detached:

   ```shell
   grep -H "vm-9999-pvc-<uid>" /etc/pve/qemu-server/*.conf
   ```

5. Swap the disks:

   ```shell
   lvrename pve vm-9999-pvc-<uid> vm-9999-pvc-<uid>-old
   lvrename pve vm-<spare>-disk-N vm-9999-pvc-<uid>
   ```

6. Start the app and turn auto-sync back on, with the settings in
   `apps/<name>.yaml`:

   ```shell
   kubectl -n <namespace> scale deploy <deployment> --replicas=1
   kubectl -n argocd patch application <argo-app> --type merge \
     -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}'
   ```

7. Once the app is good, remove the spare VM and the old disk:

   ```shell
   qm destroy <spare> --purge
   lvremove pve/vm-9999-pvc-<uid>-old
   ```

   `qm destroy` skips the renamed disk: the spare's config still names
   `vm-<spare>-disk-N`, which no longer exists.

## Verify

* The app loads with the data from the backup's date. Its log jumps from just
  before 02:14 to the restart.
* For sqlite apps, the database passes `PRAGMA integrity_check`.
* `grep -H "vm-9999-pvc-<uid>" /etc/pve/qemu-server/*.conf` shows it attached
  with `backup=1`. It may be on another VM than before.

## If something goes wrong

* **The app won't start or the data is wrong:** scale it to 0, wait for the
  disk to detach (step 4), and swap back:
  `lvrename pve vm-9999-pvc-<uid> vm-9999-pvc-<uid>-bad`, then
  `lvrename pve vm-9999-pvc-<uid>-old vm-9999-pvc-<uid>`. Start it again. Try an
  older archive, or delete the `-bad` disk.
* **`lvrename` says the volume is in use:** the disk is still attached. Go back
  to step 4.
* **The pod is stuck `ContainerCreating` with an attach error:** read
  `kubectl -n <namespace> describe pod`. The plugin attaches by name, so the
  disk under `vm-9999-pvc-<uid>` must exist on `local-lvm`.
