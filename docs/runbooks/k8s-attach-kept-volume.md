# Kubernetes: attach a kept volume on a new cluster

**When:** an app moves to a rebuilt or replacement cluster on the same Proxmox
host, and its `proxmox` volume should come with it. This is part of every
cluster replacement ([ADR 0011](../decisions/0011-replace-dont-migrate-cluster.md)).
Once per volume.

`proxmox` volumes are disks named `vm-9999-pvc-<uid>` on `local-lvm`. No VM
owns them, so they survive when the old cluster's VMs are deleted. The new
cluster knows nothing about them. A hand-written PV names the disk and is
reserved for the app's PVC. When Argo CD creates the PVC, it binds to that PV
and doesn't provision a new empty disk.

## Before you start

* Have the new cluster's kubeconfig. The just recipe uses the one for
  `TF_WORKSPACE`.
* Have root SSH to `pve.lan.qidux.com`.
* List the old cluster's volumes, with their PVCs and disks, while you can still
  read it:

  ```shell
  kubectl get pv -o custom-columns=NS:.spec.claimRef.namespace,PVC:.spec.claimRef.name,HANDLE:.spec.csi.volumeHandle
  ```

  The disk is the last part of the handle. Without the old cluster, use
  `pvesm list local-lvm` on the host, and match disks to apps by size and
  contents.
* Two clusters must never attach the same disk. The app has to be at 0
  replicas on the old cluster, with its Argo CD auto-sync off, before you start.
* Do this before the new cluster's Argo CD syncs the app. If the app already
  started on a new empty volume, see "If something goes wrong".

## Steps

1. On the old cluster, stop the app and keep it stopped:

   ```shell
   kubectl -n argocd patch application <argo-app> --type json \
     -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'
   kubectl -n <namespace> scale deploy <deployment> --replicas=0
   ```

   When the old cluster is being deleted, deleting its VMs also detaches the
   disks.
2. Create the PV on the new cluster:

   ```shell
   just k8s-attach-volume <namespace> <pvc> vm-9999-pvc-<uid>
   ```

   The script refuses if a VM still has the disk, if a PV already uses it, or
   if the PVC is already bound to another PV
   ([script](../../scripts/attach-pvc-disk.sh)). The PV is named `pvc-<uid>`
   after the disk, its size is the disk's size, and it has `backup=1`.
3. Sync the app on the new cluster. Argo CD creates the PVC from git, and the
   PVC binds to the PV at once, before a pod is scheduled. The Helm charts
   (prowlarr, radarr, sabnzbd) don't set `replicas`. Scale them to 1 if they
   stay at 0.

## Verify

* `kubectl -n <namespace> get pvc <pvc>` shows `Bound` to `pvc-<uid>`.
* The app loads with its settings and history.
* On the host, `grep -H vm-9999-pvc-<uid> /etc/pve/qemu-server/*.conf` shows the
  disk on a new cluster VM with `backup=1`. `pvesm list local-lvm` has no new
  `vm-9999-pvc-*` disk for this app.
* After the next 02:14 run, the vzdump log names the disk.

## If something goes wrong

* **The PVC is bound to a new, empty disk:** Argo CD created it before the PV
  existed. Scale the app to 0 and turn off auto-sync. Delete the PVC, then its
  PV (`Retain` keeps the empty disk). Run step 2 and turn auto-sync back on.
  Remove the empty disk with
  [prune unused volumes](./k8s-prune-unused-volumes.md).
* **The pod is stuck `ContainerCreating` with an attach error:** check that no
  VM of the old cluster still has the disk (`grep` above), then
  `kubectl -n <namespace> describe pod`.
* **The wrong disk was attached:** scale to 0. Delete the PVC and the PV: the
  disk stays. Run step 2 with the right disk.
