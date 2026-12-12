# 0014: Keep k3s's Traefik and servicelb; local-path stays off

**Date:** 2026-12-12

## Context

* k3s bundles add-ons that it installs unless they are disabled: Traefik,
  servicelb, the `local-path` provisioner, metrics-server and CoreDNS.
* Ingress runs on the bundled Traefik and servicelb. Every app's Ingress uses
  them, and so do the redirect to HTTPS
  ([traefik-config.yaml](../../metal/manifests/traefik-config.yaml)) and the
  DNS records that point at every node IP. Since the move off Nomad (#31),
  nothing else serves ingress.
* App volumes use Proxmox CSI
  ([ADR 0007](./0007-block-storage-csi.md)). A second default StorageClass
  would give some PVCs a disk that only exists on one node.
* The green cluster moves to k3s v1.36, which ships Traefik v3 (#13).

## Decision

* **Traefik and servicelb:** keep the bundled ones, configured through the
  `HelmChartConfig` in `metal/manifests/`.
* **`local-path`:** off (`--disable=local-storage` in
  [k3s.yml](../../metal/group_vars/all/k3s.yml)).
* The other bundled add-ons stay on.

## Consequences

* k3s chooses the Traefik version: a k3s update can change the chart's values
  schema. Check `traefik-config.yaml` against the new chart whenever
  `k3s_version` changes.
* Ingress settings live in `metal/` rather than `platform/`, and reach the
  cluster through Ansible.
* `proxmox` is the only StorageClass that provisions disks.
* Moving to another ingress controller, or to Gateway API, means a new
  decision. It can be made on a running cluster: disabling Traefik doesn't need
  a rebuild.
