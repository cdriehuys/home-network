# 0012: Argo CD installs the apps from a root Application, not Terraform

**Date:** 2026-12-10

Supersedes the part of [ADR 0011](./0011-replace-dont-migrate-cluster.md)
that moves `apps/` to the `s3` backend.

## Context

* An `apps/` Terraform stack made one Argo CD Application per app through
  the argocd provider. The provider needs an API token, which can only be
  made by hand after `platform/` has installed Argo CD. So a new cluster
  couldn't come up in one pass (#19, #22).
* That stack's state is in Terraform Cloud, which is unreachable
  ([ADR 0011](./0011-replace-dont-migrate-cluster.md)).
* Production's Applications sync `apps/<name>/` from `HEAD`. Nothing can
  apply to production until the cutover (#27), so whatever replaces the stack
  must not change what those Applications read.

## Decision

* `platform/` installs one root Application with the `argocd-apps` Helm
  chart ([apps.tf](../../platform/apps.tf)). It needs no token, and like the
  certificates chart it needs no CRD at plan time.
* The root syncs the top-level `apps/*.yaml` files, one Application per
  app, and never recurses into the app directories. Production reads only
  the directories, so the new files don't reach it.
* Child Applications have the `resources-finalizer.argocd.argoproj.io`
  finalizer: deleting `apps/<name>.yaml` deletes the app's workloads. The
  root has none, so removing it leaves the apps running.
* The root ignores the children's `spec.syncPolicy`
  (`RespectIgnoreDifferences`). The volume runbooks turn an app's auto-sync
  off with `kubectl`, and the root's self-heal would undo that.
* Each instance picks the files with `apps_include`. `proof` runs only
  `homepage`, so it never runs apps that act on the outside world next to
  production.
* The private apps get the same treatment, without naming their
  repository here. `platform/` makes their Application and repository
  credential from two variables that only `local.auto.tfvars` sets. Without
  them, there are no private apps.

## Consequences

* `just metal platform` builds a cluster with its apps. There's no
  `just apps`, no `apps/` state, and nothing needs `terraform`.
* Apps start syncing during `just platform`. Sealing keys and kept disks have
  to be restored before it, right after `just metal`.
* A `syncPolicy` change in `apps/<name>.yaml` doesn't reach an existing
  Application. Patch those by hand.
* Until the cutover, production's Applications are as the old stack left
  them, and a new `apps/<name>.yaml` doesn't deploy there. To add an app to
  production before then, `kubectl apply` its file.
* Tearing down an instance means deleting its Applications before Argo CD,
  or their finalizers block the `argocd` namespace.
