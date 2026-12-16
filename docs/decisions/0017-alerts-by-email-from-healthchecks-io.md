# 0017: Alerts reach the owner by email from healthchecks.io

**Date:** 2026-12-16

Supersedes the "Nothing alerts" consequence in [ADR 0015](./0015-renew-k3s-certificates-by-restart.md).

## Context

* Failures on the cluster are silent. kine's compaction stopped for 76 days
  and showed only in `just k8s-report`
  ([quirks](../systems/kubernetes.md#quirks)). A failed certificate renewal
  shows only as a failed systemd unit (ADR 0015).
* A Prometheus and Grafana stack ran before. It was never fully set up, never
  warned of anything, and used more resources than the apps.
* The checks worth having are a few yes-or-no questions: is compaction
  keeping up, did the weekly renewal pass, and next, is a host low on disk or
  memory (#66). None of them needs history or graphs.
* A check that runs on a host can't report that the host is down. Something
  outside has to notice when reports stop.

## Decision

* Hosted [healthchecks.io](https://healthchecks.io) sends every alert, by
  email. It emails when a check reports a failure, and when a check sends
  nothing within its period plus a grace time.
* Each check is a systemd oneshot unit, most on a timer. Its `ExecStopPost`
  runs `hc-ping`, which reports the unit's exit status with its output from
  that run as the body, so the email says what failed.
* Ansible creates or updates each check through the healthchecks.io API, so
  a cluster built from `metal/` has its checks without manual steps. The
  `healthchecks` role in [metal/](../../metal/roles/healthchecks/) holds the
  shared parts.
* Checks are named `<instance>-<host>-<check>` and tagged with the instance.
* Rejected for now: a metrics stack, for the reasons above, and a
  self-hosted dead-man's switch, which would go down with what it watches.

## Consequences

* A stopped VM, a stopped timer or a broken script shows up as a late check.
* Alerts depend on an outside service and on the hosts reaching the
  internet. The free plan allows 20 checks.
* The project's API key is in the Ansible vault, and each host keeps its own
  ping URLs under `/etc/healthchecks/`. Neither is in git.
* Tearing down an instance includes deleting its checks, or they email when
  they go late.
* A metrics stack added later can send to the same email, and healthchecks.io
  can watch that stack too.
