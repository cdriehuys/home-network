# Decisions

Short records of why things are set up the way they are. Each one is numbered,
dated, and covers **Context**, **Decision**, and **Consequences** in a few
lines. Don't change an old decision; write a new one that supersedes it.

When a new decision replaces all or part of an old one:

* Under the new record's date, add `Supersedes [ADR NNNN](./NNNN-….md)`, or
  `Supersedes the <part> in [ADR NNNN](…)` when it replaces only part of it.
* Under the old record's date, add `**Superseded by:** [ADR NNNN](./NNNN-….md)`,
  naming the part if only part is replaced. This line is the only change made to
  an old record.
* In the table below, add `(superseded by NNNN)` or `(partly superseded by
  NNNN)` after the old decision's title.

| # | Decision | Date |
|---|----------|------|
| 0001 | [Documentation structure](./0001-documentation-structure.md) (partly superseded by 0008) | 2026-12-07 |
| 0002 | [Drive inventory in the repo](./0002-drive-inventory.md) | 2026-12-07 |
| 0003 | [Inventory lists working drives only](./0003-inventory-working-drives-only.md) | 2026-12-07 |
| 0004 | [Retire Nomad before building the green cluster](./0004-retire-nomad-before-green-cluster.md) (partly superseded by 0009) | 2026-12-07 |
| 0005 | [Home Assistant YAML holds only what the UI can't do](./0005-home-assistant-config.md) | 2026-12-08 |
| 0006 | [Reference docs describe the present](./0006-reference-docs-describe-the-present.md) | 2026-12-09 |
| 0007 | [Use Proxmox CSI for app volumes](./0007-block-storage-csi.md) | 2026-12-09 |
| 0008 | [Runbooks also cover routine tasks](./0008-runbooks-for-tasks.md) | 2026-12-09 |
| 0009 | [Make the cluster rebuildable before choosing how to replace it](./0009-rebuildable-before-blue-green.md) | 2026-12-09 |
| 0010 | [OpenTofu, with state in Backblaze B2](./0010-opentofu-state-in-b2.md) | 2026-12-10 |
| 0011 | [Replace the cluster instead of migrating its Terraform Cloud state; how it's upgraded](./0011-replace-dont-migrate-cluster.md) (partly superseded by 0012, 0016) | 2026-12-10 |
| 0012 | [Argo CD installs the apps from a root Application, not Terraform](./0012-argocd-app-of-apps.md) | 2026-12-10 |
| 0013 | [The k3s server keeps SQLite and runs only the control plane](./0013-k3s-server-sqlite-control-plane-only.md) | 2026-12-10 |
| 0014 | [Keep k3s's Traefik and servicelb; local-path stays off](./0014-keep-k3s-bundled-traefik.md) | 2026-12-12 |
| 0015 | [Renew k3s certificates with a weekly check and restart](./0015-renew-k3s-certificates-by-restart.md) (partly superseded by 0017) | 2026-12-12 |
| 0016 | [Pet-named cluster instances, a stable apps domain and two IP blocks](./0016-pet-named-instances-stable-apps-domain.md) | 2026-12-14 |
| 0017 | [Alerts reach the owner by email from healthchecks.io](./0017-alerts-by-email-from-healthchecks-io.md) | 2026-12-16 |
| 0018 | [Renovate opens a PR when a pinned version falls behind](./0018-renovate-for-dependency-updates.md) | 2026-12-16 |
| 0019 | [Plain manifests for apps, images pinned by version and digest](./0019-plain-manifests-and-image-digests.md) | 2026-12-19 |
