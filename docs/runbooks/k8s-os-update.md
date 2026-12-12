# Kubernetes: OS updates

**When:** monthly, and soon after a Debian security advisory for the kernel
or for something unattended-upgrades doesn't restart. Security packages
install daily on their own, but nothing reboots a node for a new kernel
without this ([OS updates](../systems/kubernetes.md#os-updates)).

## Before you start

* Run it with the instance's `TF_WORKSPACE` set, and `KUBECONFIG` for the
  checks below, as in the
  [throwaway instance runbook](./k8s-throwaway-instance.md).
* All nodes are `Ready` (`kubectl get nodes`). The playbook drains one node
  at a time, so the others need room for its pods.
* Expect short outages:
  * While the Z-Wave agent (`zwave_vm`) is drained, zwave-js is down.
  * With only one agent, as in `proof`, every app is down while it updates.
  * The server reboots last: the API is down for a minute or two, and apps
    keep serving.

## Steps

1. `just metal-os-update`. For each agent, then the server, the
   [playbook](../../metal/os-update.yml) drains the node, runs
   `apt dist-upgrade`, reboots if `/var/run/reboot-required` exists, waits for
   `Ready` and uncordons it. Any failure stops the run.

## Verify

* `kubectl get nodes -o wide`: every node `Ready`, none
  `SchedulingDisabled`, and the same kernel version on every node.
* `kubectl -n argocd get applications`: every app `Synced` and `Healthy`.

## If something goes wrong

The node that failed stays cordoned, and the rest aren't touched.

* **Drain times out:** a PodDisruptionBudget or a stuck pod blocks it.
  `kubectl get pods -A -o wide --field-selector spec.nodeName=<node>` shows
  what's left. Fix that, then run the recipe again.
* **The node doesn't come back after the reboot:** open its console in the
  Proxmox UI. If it boots but isn't `Ready`, `just ssh <node>`, then
  `journalctl -u k3s-agent` (`k3s` on the server).
* **The node can't be fixed:** for an agent, replace it
  ([Kubernetes: replace an agent](./k8s-replace-agent.md)). For the server,
  restore its VM from the nightly backup in the Proxmox UI.
* **Once it's fixed:** `kubectl uncordon <node>`, then run the recipe again.
  Nodes that are already up to date only drain and uncordon.
