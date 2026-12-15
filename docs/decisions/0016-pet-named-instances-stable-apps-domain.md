# 0016: Pet-named cluster instances, a stable apps domain and two IP blocks

**Date:** 2026-12-14

Supersedes the part of [ADR 0011](./0011-replace-dont-migrate-cluster.md)
that builds the replacement cluster into the `default` workspaces.

## Context

* Each cluster instance is an OpenTofu workspace of `metal/` and `platform/`
  (#48). Production was to be the `default` workspace, with its VM names
  (`k8s-server`, `k8s-agent-N`), IPs (.5–.8) and domain
  (`proxy2.lan.qidux.com`) as the variable defaults.
* A new cluster can't take those names, IPs or that domain while the old one
  runs. So each replacement needed downtime or a rename, and the host's RAM
  already makes a side-by-side swap tight
  ([ADR 0009](./0009-rebuildable-before-blue-green.md)).
* App URLs named the cluster: `proxy2` was written into 19 places in `apps/`,
  and into the DNS records and the magic-mirror kiosk.
* Clusters are replaced, not upgraded in place, whenever the server or the
  datastore changes ([ADR 0011](./0011-replace-dont-migrate-cluster.md)).
  That will keep happening.

## Decision

* **Names:** every instance has a pet name, one short lowercase word such as
  `otter`. It is the workspace, the VM prefix (`otter-server`,
  `otter-agent-1`), the suffix of the Proxmox CSI role, user and token, and
  of the Z-Wave USB mapping, and the instance's own domain
  `otter.lan.qidux.com` (Argo CD is at `argocd.otter.lan.qidux.com`). No
  instance uses the `default` workspace, and the variable defaults describe
  no instance. `just new-instance` picks a free name and writes the
  instance's tfvars.
* **Apps domain:** apps are at `<app>.apps.lan.qidux.com` on every instance,
  and the manifests in `apps/` name only that domain. Each instance's
  wildcard certificate covers both `apps.lan.qidux.com` and its own domain.
  DNS points `apps` at the live instance's node IPs, so a cutover changes
  that one DNS entry and nothing in `apps/`.
* **IPs:** two blocks of eight, A (.16–.23) and B (.24–.31), outside the
  DHCP range. Each instance takes the free one, its server on the first
  address and up to seven agents after it. A replacement takes the block the
  live instance doesn't use.
* **The live instance** is set in its tfvars: every app (`apps_include`),
  any private apps, and the Z-Wave stick (`zwave_agent`). Other instances run
  only homepage.

## Consequences

* A replacement can be built next to the live cluster with no renaming, then
  apps move one at a time, with the RAM limits of
  [ADR 0009](./0009-rebuildable-before-blue-green.md) still applying.
* Only one instance can hold the Z-Wave stick at a time. Moving it means
  `zwave_agent = 0` on one instance and a number on the other, applied in
  that order.
* The cluster from before this decision keeps `k8s-*`, .5–.8 and `proxy2`
  until it's replaced (#27). Until then, ingresses list both the `proxy2`
  and the `apps` host. Its certificate covers only `proxy2`.
* DNS entries are per instance: one for its own domain, plus `apps` for the
  live one. The unbound role doesn't delete files for removed entries, so
  tearing an instance down includes deleting its file on the Pis.
* A third instance can't run while two hold both blocks.
* Anything that allows the cluster by IP must allow both blocks, or be
  changed at each cutover. Today that's the NFS share
  `/mnt/Primary/applications` ([TrueNAS](../systems/truenas.md)).
* Let's Encrypt's limit of 5 duplicate certificates per week applies to each
  set of names. Each instance's set includes its own domain, so rebuilding
  one instance doesn't count against another.
