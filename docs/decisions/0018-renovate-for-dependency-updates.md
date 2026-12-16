# 0018: Renovate opens a PR when a pinned version falls behind

**Date:** 2026-12-16

## Context

* Versions are pinned in many formats: image tags in `apps/`, Helm chart
  dependencies and `appVersion`s, `helm_release` versions and providers in
  `metal/` and `platform/`, `k3s_version`, `requirements.yml`, the Debian ISO
  in the Packer template, the devcontainer's tool versions, and
  `pyproject.toml`. Nothing reports when they fall behind.
* Dependabot reads only some of these. It has no way to read `k3s_version`,
  a `helm_release` or the Debian ISO URL.
* Merging a change deploys it only for Argo CD apps. Everything else needs a
  `tofu apply`, an Ansible run, a new template or a container rebuild.
* The devcontainer pinned a checksum next to each tool's version, so a
  version bump also needed a hand-edited hash.

## Decision

* The hosted Mend Renovate GitHub App watches the repo, using
  [renovate.json](../../renovate.json). It opens PRs on a weekly schedule,
  and its Dependency Dashboard issue lists every pin it found and every
  pending update.
* A pin that no built-in manager reads gets a comment on the line above it:
  `# renovate: datasource=<datasource> depName=<name>`. One regex manager
  reads them all. The Debian ISO has its own manager, which reads Debian's
  release directory listing.
* Every image and tool is pinned to a version. Nothing uses `latest` or an
  untagged image.
* The devcontainer checks each download against the checksum file published
  with its release, fetched at build time, rather than a hash kept in the repo.
* Nothing automerges. Minor versions of k3s, kubectl and Cilium, and major
  versions of Argo CD, cert-manager and Debian, wait for approval on the
  dashboard. k3s and kubectl get one PR per minor version, so Kubernetes
  moves one minor at a time ([ADR 0011](./0011-replace-dont-migrate-cluster.md)).
* Rejected: Dependabot, which can't read most of the pins. Also rejected: a
  self-hosted Renovate. A GitHub Actions run would need a token to manage. A
  CronJob on the cluster would go quiet whenever the cluster is broken.

## Consequences

* [Renovate: apply an update PR](../runbooks/renovate-update-pr.md) says how
  to apply each kind of update after merging it.
* The hosted app can't run commands after a bump. A Debian ISO PR needs its
  `iso_checksum` updated by hand before it's merged, and a change to a version
  listed in a systems page needs that page updated in the same PR.
* A new pin that isn't in a format a built-in manager reads needs a
  `# renovate:` comment, or Renovate never sees it. The dashboard shows what
  was found.
* A devcontainer build trusts the checksum file served with the download.
  That protects against a corrupt download, but not against a compromised
  release.
