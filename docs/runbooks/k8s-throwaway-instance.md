# Kubernetes: bring up and tear down a throwaway instance

**When:** to test changes to `metal/` or `platform/` on a cluster next to
the live one, without touching it. The same steps bring up an instance that
will go live; it then skips the tear-down. See
[Instances](../systems/kubernetes.md#instances) for how names, IPs, state and
kubeconfigs stay apart. The examples use the name `otter`.

## Before you start

* `.env` is filled in
  ([Bootstrap from zero](../systems/kubernetes.md#bootstrap-from-zero), step 2).
* `just new-instance --agents 1` has written `metal/otter.tfvars` and
  `platform/otter.tfvars`, with a free name and IP block. It runs only
  homepage and has no Z-Wave stick.
* The IP block it printed is free and outside the DHCP range: no ping or ARP
  reply, and not in the router's leases.
* No LAN host has the instance's name: `dig otter.lan.qidux.com @ns1.lan.qidux.com`
  returns nothing. The DNS redirect zone in step 4 would hide it.
* The host has RAM for the VMs: 8 GB for a server and one agent. Check the
  free RAM with `just pve-report` ([capacity](../systems/proxmox.md#capacity)),
  and stop Plex if it isn't enough.
* Every command below runs with `TF_WORKSPACE` set. Export it once:
  `export TF_WORKSPACE=otter`.

## Steps

1. `just metal`. The first `tofu init` in a new workspace may ask to create
   it. If it fails because the workspace doesn't exist, create it with
   `env -u TF_WORKSPACE just tofu metal workspace new otter` and run again.
   This writes the instance's kubeconfig to `platform/.kubeconfig.otter`.
2. `just platform`, in one pass. Create the platform workspace the same way
   as in step 1, if needed. Its root Argo CD Application syncs only the apps
   in `apps_include` (`homepage`, as `just new-instance` writes it). To test Applications in a
   branch that isn't merged, push it and run
   `TF_VAR_apps_revision=<branch> just platform`.
3. Point `kubectl` at the instance: `export KUBECONFIG=$PWD/platform/.kubeconfig.otter`.
4. DNS: add the entry `just new-instance` printed to `unbound_static_routes` in
   [provisioning/group_vars/dns/dns.yml](../../provisioning/group_vars/dns/dns.yml),
   with the instance's node IPs. Don't commit it for a throwaway:

   ```yaml
   otter:
     hostname: otter.lan.qidux.com
     ips:
       - "192.168.1.16"
       - "192.168.1.17"
   ```

   Then run `ansible-playbook -i inventory.yml dns.yml` from `provisioning/`.

## Verify

* `kubectl -n argocd get applications`: `root` and `homepage`, both `Synced`
  and `Healthy`.

* `kubectl get nodes`: every node `Ready`.
* `kubectl -n cilium get pods`: all `Running`.
* `helm -n cert-manager status certificates`: `deployed`.
* `kubectl get clusterissuer`: both `Ready`.
* `kubectl get certificate -n default lan-wildcard`: `Ready`.
* `curl -sS -o /dev/null -w '%{http_code}\n' https://argocd.otter.lan.qidux.com`
  answers `200`, **without** `-k`. If it fails with a self-signed certificate,
  check that `kubectl -n argocd get secret lan-wildcard-tls` has data; if
  not, restart reflector (see the [quirk](../systems/kubernetes.md#quirks)).
* Homepage answers `200`, **without** `-k`:

  ```shell
  curl -sS -o /dev/null -w '%{http_code}\n' \
    --resolve apps.lan.qidux.com:443:192.168.1.16 https://apps.lan.qidux.com/
  ```

  Use the instance's server IP. Apps answer only under the shared `apps`
  domain, never `<app>.otter.lan.qidux.com`, and that DNS entry points at the
  live instance ([Instances](../systems/kubernetes.md#instances)), so
  `--resolve` sends the request to this one. To open it in a browser, map
  `apps.lan.qidux.com` to the server IP in your own hosts file, not in DNS.
* A PVC on `proxmox` binds, with a pod using it:

  ```shell
  kubectl apply -f - <<'EOF'
  apiVersion: v1
  kind: PersistentVolumeClaim
  metadata: {name: test-pvc}
  spec:
    accessModes: [ReadWriteOnce]
    storageClassName: proxmox
    resources: {requests: {storage: 1Gi}}
  ---
  apiVersion: v1
  kind: Pod
  metadata: {name: test-pvc}
  spec:
    containers:
      - {name: c, image: busybox, command: [sleep, "3600"], volumeMounts: [{name: v, mountPath: /data}]}
    volumes:
      - {name: v, persistentVolumeClaim: {claimName: test-pvc}}
  EOF
  kubectl get pvc test-pvc
  ```

## Tear down

Do every step: the instance shares the Proxmox host, B2 and the DNS Pis with
the live instance.

1. Delete the apps while Argo CD still runs:
   `kubectl -n argocd delete application root`, then
   `kubectl -n argocd delete application --all`. Each app's finalizer
   needs Argo CD to delete its workloads. After `destroy` removes Argo CD,
   nothing clears the finalizer and the `argocd` namespace hangs.
2. `kubectl delete pod/test-pvc pvc/test-pvc`, then
   `just k8s-prune-volumes --delete`. The class is `Retain`, and the
   `vm-9999-pvc-*` disk isn't part of any VM, so destroying the VMs leaves it.
3. `just tofu platform destroy -var-file=otter.tfvars`, then
   `just tofu metal destroy -var-file=otter.tfvars`.
4. Remove the DNS entry from `dns.yml`. The role doesn't delete files for
   removed routes, so delete it on both Pis too. The Pis take the `ansible`
   user, as in `provisioning/dns.yml`:

   ```shell
   ansible dns -i provisioning/inventory.yml -u ansible -b -m file -a 'path=/etc/unbound/unbound.conf.d/otter.conf state=absent'
   ansible dns -i provisioning/inventory.yml -u ansible -b -m service -a 'name=unbound state=restarted'
   ```

5. Delete the instance's checks on [healthchecks.io](../systems/healthchecks.md):
   filter the project's checks by the tag `otter` and delete each. Left
   behind, they email when they go late.
6. Delete the workspaces and the kubeconfig:

   ```shell
   unset TF_WORKSPACE
   just tofu platform workspace delete otter
   just tofu metal workspace delete otter
   rm platform/.kubeconfig.otter metal/otter.tfvars platform/otter.tfvars
   ```

7. Check on the host that nothing is left: no `otter-*` VMs (`qm list`), no
   `vm-9999-pvc-*` disk with no PV (`just k8s-prune-volumes` with the live
   instance's kubeconfig), and no `CSI-otter` role, `kubernetes-csi-otter@pve` user or
   token (`pveum role list`, `pveum user list`). Start Plex again if you
   stopped it.

## If something goes wrong

* **The certificate stays not `Ready`:** `kubectl describe certificaterequest -n default`
  and `kubectl -n cert-manager logs deploy/cert-manager`. Let's Encrypt allows
  5 failed validations per name per hour. While you debug, set
  `cert_issuer = "letsencrypt-staging"` in `platform/otter.tfvars` and apply.
  Set it back once issuance works: the staging certificate isn't trusted.
* **`destroy` hangs on the `argocd` namespace:** an Application still has
  Argo CD's finalizer, and Argo CD is already gone, so nothing clears it
  (step 1 was skipped or didn't finish). `kubectl describe ns argocd` names
  it. Remove the finalizer and the destroy carries on:
  `kubectl -n argocd patch application <name> --type json -p '[{"op":"remove","path":"/metadata/finalizers"}]'`.
* **`destroy` hangs on another namespace:** something has a finalizer. If the
  VMs are going away anyway, skip ahead: destroy `metal`, then delete the
  platform workspace with `workspace delete -force otter`.
* **Another instance changed:** stop. Check that `TF_WORKSPACE` named this
  instance for every command. The justfile refuses `metal-provision` and
  `platform` without it or without the instance's tfvars, but `just tofu`
  doesn't check.
