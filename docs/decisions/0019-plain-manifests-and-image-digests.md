# 0019: Plain manifests for apps, images pinned by version and digest

**Date:** 2026-12-19

Extends [ADR 0018](./0018-renovate-for-dependency-updates.md), which pins
versions only.

## Context

* `apps/` mixed plain manifests, three nearly identical local Helm charts and
  a wrapper around a third-party chart. Each chart had one user and one set
  of values, so its templates only made the result harder to read.
* A tag can be pushed again with different contents. linuxserver rebuilds its
  version tags regularly. So a tag doesn't say what runs, and two nodes can
  run different builds of it.
* Updates to prowlarr and sonarr hung. The new pod was scheduled on another
  node and waited for a ReadWriteOnce volume that the old pod still held.

## Decision

* Apps are plain manifests in `apps/<name>/`. An app whose config files should
  roll its pod uses kustomize's `configMapGenerator`.
* Helm is for software whose upstream chart carries CRDs or RBAC that would
  otherwise have to be merged by hand on every update. In `apps/`, that's only
  sealed-secrets.
* Every image named in `apps/`, `debugging/` and `scripts/` is pinned as
  `version@sha256:<digest>`, with the digest of the multi-arch index. Renovate
  adds missing digests and updates them.
* An app with a ReadWriteOnce volume uses `strategy: Recreate`.
* Deployments are labelled and selected by `app: <name>`.
* Rejected: pinning the images of the `platform/` charts. They stay pinned by
  chart version. A digest in the values overrides the chart's own image, so
  every chart update would also need each of its images updated to match.

## Consequences

* What runs is what's in git. A rebuilt tag arrives as a PR, not at the next
  pull.
* Digest-only PRs are frequent. Renovate groups them into one.
* The sealed-secrets image has to be kept at its chart's `appVersion`.
  Renovate updates both in one PR.
* An update to an app with a volume stops it for as long as the new pod takes
  to start.
* The `platform/` images still depend on tags that could be pushed again.
