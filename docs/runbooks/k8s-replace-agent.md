# Kubernetes: replace an agent

**When:** a new VM template should reach an agent, for example after
`just create-vm-template` or a new Debian release. Replace agents one at a
time. Package updates don't need this: see
[Kubernetes: OS updates](./k8s-os-update.md). The server isn't replaced this
way: a new server means a new cluster
([ADR 0011](../decisions/0011-replace-dont-migrate-cluster.md)).

## Before you start

* Every command below runs with the instance's `TF_WORKSPACE` and
  `KUBECONFIG` set, as in the
  [throwaway instance runbook](./k8s-throwaway-instance.md). The examples
  use `proof`. For production, leave out `-var-file`.
* The new template exists, and `vm_template` names it: the default in
  [metal/vars.tf](../../metal/vars.tf) for production, or
  `metal/<workspace>.tfvars`. Then
  `just tofu metal plan -var-file=proof.tfvars` shows **no changes**:
  existing VMs ignore the template.
* The other nodes have room for the agent's pods. With only one agent, as in
  `proof`, its apps are down until step 5.
* Replacing the Z-Wave agent (`zwave_vm`) stops zwave-js until step 5.
* The VM's disk is lost. Anything on a `proxmox` volume moves with its pod;
  anything else on the node is gone.

## Steps

1. Drain the agent:
   `kubectl drain proof-agent-1 --ignore-daemonsets --delete-emptydir-data`.
2. Check on the host that no app volume is still attached: `qm list` for
   the VM ID, then `qm config <id> | grep -E '^scsi'` shows only `scsi0`. A
   `vm-9999-pvc-*` disk there means a pod still uses it: find it with
   `kubectl get pods -A -o wide | grep proof-agent-1`.
3. Delete the node, so the new VM can join with the same name. k3s refuses a
   node that comes back with a new node password:
   `kubectl delete node proof-agent-1`.
4. Replace the VM. The plan should show one to add and one to destroy:

   ```shell
   just tofu metal apply -var-file=proof.tfvars \
     -replace='proxmox_virtual_environment_vm.k8s["proof-agent-1"]'
   ```

5. `just metal-configure` joins it to the cluster. It runs on every node and
   upgrades their packages, without rebooting.
6. `just platform` puts back the node labels: the Proxmox CSI topology labels
   on every node, and the Z-Wave label. Without the zone label, new volumes
   on the node fail.

## Verify

* `kubectl get nodes -o wide`: the agent is `Ready` and schedulable.
* The agent was cloned from the new template: the `clone` block in
  `just tofu metal state show 'proxmox_virtual_environment_vm.k8s["proof-agent-1"]'`
  has the template's ID (`qm list` on the host).
* `kubectl get node proof-agent-1 --show-labels` includes
  `topology.kubernetes.io/zone=pve`.
* Pods that were drained are `Running` again: `kubectl get pods -A | grep -v Running`.

## If something goes wrong

* **The plan in "Before you start" wants to replace VMs:** stop.
  Something other than the template changed. Read the plan before going on.
* **`apply` fails with "No template named …":** `vm_template` doesn't match
  a template on the host. The error lists the ones that exist.
* **The agent doesn't join:** `just ssh proof-agent-1`, then
  `journalctl -u k3s-agent`. "Node password rejected" means the old node
  password is still in the cluster: `kubectl -n kube-system delete secret proof-agent-1.node-password.k3s`,
  then `sudo systemctl restart k3s-agent`.
* **A pod with a `proxmox` volume stays in `ContainerCreating`:**
  `kubectl describe pod` shows the attach error. The disk should be detached
  in Proxmox; see [Proxmox CSI](../systems/kubernetes.md#proxmox-csi).
