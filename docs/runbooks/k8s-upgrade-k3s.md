# Kubernetes: upgrade k3s

**When:** Renovate opens a PR that bumps `k3s_version` in
[k3s.yml](../../metal/group_vars/all/k3s.yml). A patch release arrives as an
ordinary PR. A new minor version waits for approval on the Dependency
Dashboard ([ADR 0018](../decisions/0018-renovate-for-dependency-updates.md)).

This covers in-place upgrades: patch releases, and one minor version at a
time. If the server is several minor versions behind, build a new cluster
instead ([ADR 0011](../decisions/0011-replace-dont-migrate-cluster.md)).

## Before you start

* **For a new minor version:** check that the installed Cilium and
  cert-manager support it, using each project's compatibility table. If they
  don't, upgrade them first ([Renovate: apply an update PR](./renovate-update-pr.md)),
  or leave the k3s PR waiting.
* Check the new k3s release's Traefik chart against
  [traefik-config.yaml](../../metal/manifests/traefik-config.yaml)
  ([Traefik settings](../systems/kubernetes.md#traefik-settings)).
* Make sure the Proxmox backup of the server VM (`<pet>-server`) is recent.
  A k3s release can migrate the datastore. Going back means restoring that
  backup.
* Run [OS updates](./k8s-os-update.md) first. `site.yml` also upgrades every
  package, and this way the run below changes only k3s.
* Set the instance's `TF_WORKSPACE`, and `KUBECONFIG` for the checks.

## Steps

1. Merge the k3s PR, and the kubectl PR for the same minor version if there is
   one, then pull.
2. Upgrade the server: `just metal-configure --limit k8s_server`. The
   `k3s_server` role reinstalls k3s when the installed version is older than
   `k3s_version`. The API is down while k3s restarts, and apps keep serving.
3. Wait until `kubectl get nodes` shows the server `Ready` at the new version.
4. Upgrade each agent, one at a time: `just metal-configure --limit <agent>`,
   then wait until it's `Ready` at the new version. Pods keep running while the
   agent restarts. `<agent>` is the agent's IP address, not its name: the
   inventory lists hosts by IP. `just tofu metal output vms` maps each VM name
   to its IP.

## Verify

* `kubectl get nodes -o wide`: every node `Ready`, all at the same `VERSION`.
* `kubectl -n argocd get applications`: every app `Synced` and `Healthy`.
* `curl -sI http://argocd.<pet>.lan.qidux.com` returns `308` with an
  `https://` `Location`, so Traefik took its settings.
* `just k8s-report`, and update the systems page if a version in it changed.

## If something goes wrong

* **The server doesn't come back `Ready`:** `journalctl -u k3s` on the server
  (`just ssh <pet>-server`). If the datastore is broken, restore the server VM
  from the Proxmox backup and set `k3s_version` back.
* **An agent doesn't come back:** `journalctl -u k3s-agent` on it. An agent
  can run up to three minor versions behind the server, so the other agents
  can wait while you fix it.
