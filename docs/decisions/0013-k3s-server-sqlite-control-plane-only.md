# 0013: The k3s server keeps SQLite and runs only the control plane

**Date:** 2026-12-10

## Context

* The cluster has one k3s server. With one server, k3s-ansible starts it
  without `--cluster-init`, so the datastore is SQLite (kine). Embedded etcd
  is the other choice for a single server.
* The server has no taint, so it runs app pods too. With 2 GB of RAM, k3s ran
  out of memory on restart. It has 4 GB now
  ([quirks](../systems/kubernetes.md#quirks)).
* The SQLite datastore grew to 15.7 GB because compaction fell 76 days behind.
  Why is still unknown (#38).
* Clusters are replaced, not restored
  ([ADR 0011](./0011-replace-dont-migrate-cluster.md)). App data lives on
  Proxmox CSI disks and the NAS, and the cluster's state comes back from Git
  through the one-pass bootstrap and Argo CD. The sealed-secrets key is the
  only state that matters, and it has its own backup (#23).
* RAM is the host's limit ([capacity](../systems/proxmox.md#capacity)). Three
  servers on etcd don't fit.
* On 2026-12-10 the server ran sabnzbd, sonarr, prowlarr, magic-mirror and
  sealed-secrets, using 2.5 GB. The three agents had about 5–6 GB free
  between them.

## Decision

* **Datastore:** SQLite. Etcd's advantages are snapshots and adding servers
  later. Neither helps a cluster that is rebuilt from Git and has room for
  only one server. Etcd also needs more RAM and is sensitive to slow disk
  syncs, and every VM shares one NVMe.
* **Taint:** `CriticalAddonsOnly=true:NoExecute` on the server
  ([k3s.yml](../../metal/group_vars/all/k3s.yml)). App pods run only on the
  agents.
* **Size:** 2 vCPU, 2 GB RAM, 40 GB disk
  ([vars.tf](../../metal/vars.tf)).

## Consequences

* Keeping the datastore compacted (#38) is required for the new cluster,
  since SQLite stays.
* The acceptance build (#26) checks the server's memory across a k3s
  restart. If 2 GB isn't enough without workloads, raise `server_memory`.
* Don't run `metal-configure` against the current cluster
  ([ADR 0011](./0011-replace-dont-migrate-cluster.md)). The taint would evict
  every app pod on its server.
* More than one server, or a move to etcd, means a new cluster.
* The Proxmox CSI node plugin doesn't tolerate the taint, so it doesn't run on
  the server. Nothing there mounts an app volume.
