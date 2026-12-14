# Kubernetes: move a volume to the proxmox StorageClass

**When:** an app's PVC is on another StorageClass (such as `local-path`) and
should be on `proxmox`, so it isn't tied to one node
([ADR 0009](../decisions/0009-rebuildable-before-blue-green.md)). Once per volume.

A PVC's StorageClass can't be changed, so the app gets a new PVC with a new
name, and the data is copied into it while the app is stopped.

## Before you start

* The app is down from step 2 until step 4 finishes, usually a few minutes.
* Have the cluster's kubeconfig working (`TF_WORKSPACE` set to the instance, or unset for the cluster from before instances).
* Pick the new PVC's name. It must differ from the old one. Use `<app>-config`,
  or `<app>-data` if that's taken. Sizes are whole GiB: round up.

## Steps

1. In the app's directory under `apps/`, change the PVC manifest to the new
   name with `storageClassName: proxmox` and the same size, and change the
   Deployment's `claimName` to match. Helm charts set `claimName` in
   `values.yaml`. Don't push yet: the app must stop before Argo CD syncs this.
2. Stop the app and copy its volume:

   ```shell
   just k8s-move-volume <namespace> <deployment> <old-pvc> <new-pvc> <size> [argo-app]
   ```

   The script first checks that a manifest under `apps/` has
   `claimName: <new-pvc>`, so a mistyped name stops it before anything
   changes. For an app whose manifests are in another repository, set
   `APPS_DIR` to that repository's manifest directory.

   It then turns off the Argo CD app's auto-sync, scales the Deployment to 0,
   sets the old PV to `Retain`, creates the new PVC and copies the data
   ([script](../../scripts/move-pvc.sh)). It ends by printing the size and
   entry count of both volumes. The counts should match.
3. Commit and push.
4. Turn auto-sync back on, with the settings in `apps/<name>.yaml`, then
   start the app:

   ```shell
   kubectl -n argocd patch application <argo-app> --type merge \
     -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}'
   kubectl -n <namespace> scale deploy <deployment> --replicas=1
   ```

   Argo CD syncs and prunes the old PVC. The old PV goes `Released` and keeps
   its data. The scale is needed for the Helm charts (prowlarr, radarr,
   sabnzbd): they don't set `replicas`, so Argo CD leaves the Deployment at 0.
   Apps that set `replicas` in git are started by the sync, and the scale
   changes nothing.
5. After the next nightly backup at 02:14, check the new disk was in it: the
   `vzdump` log on the host names it (`vm-9999-pvc-<uid>`). Then remove the
   old volume. For `local-path`, delete the PV, then its directory on the node
   it names (`just ssh <node>`):

   ```shell
   kubectl get pv <old-pv> -o jsonpath='{.spec.local.path}{"\n"}{.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]}{"\n"}'
   kubectl delete pv <old-pv>
   sudo rm -rf <path>   # on that node
   ```

## Verify

* `kubectl -n <namespace> get pvc` shows the new PVC `Bound` with class
  `proxmox`, and no old one.
* The app loads with its settings and history.
* For sqlite apps, the database passes `PRAGMA integrity_check`.

## If something goes wrong

* **The copy pod fails or the counts differ:** the app is still stopped and
  the old volume is untouched. Read the pod with
  `kubectl -n <namespace> describe pod move-pvc-<new-pvc>`, delete it and the
  new PVC, and run step 2 again. To give up instead, undo the step 1 edits
  and do step 4: the app comes back on the old PVC.
* **The app is broken on the new volume:** point it back at the old one. Clear
  the old PV's claim with
  `kubectl patch pv <old-pv> --type json -p '[{"op":"remove","path":"/spec/claimRef"}]'`,
  revert the manifest change (the old PVC binds to its PV again), and push.
  The new PV stays `Released`: remove it with
  [Kubernetes: prune unused volumes](./k8s-prune-unused-volumes.md).
