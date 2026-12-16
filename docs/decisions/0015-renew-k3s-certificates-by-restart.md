# 0015: Renew k3s certificates with a weekly check and restart

**Date:** 2026-12-12

**Superseded by:** [ADR 0017](./0017-alerts-by-email-from-healthchecks-io.md), for the "Nothing alerts" consequence.

## Context

* k3s client and serving certificates last 365 days. k3s renews any that are
  within 120 days of expiry when it starts (90 days before the May 2025
  releases), and only then ([k3s docs](https://docs.k3s.io/cli/certificate)).
* On 2026-12-07 nothing had restarted k3s for a year, every client
  certificate had expired, and the API refused every client
  ([quirks](../systems/kubernetes.md#quirks)).
* OS updates reboot a node only when a package needs it
  ([OS updates](../systems/kubernetes.md#os-updates)), so they can't be counted
  on to restart k3s.
* Restarting `k3s` or `k3s-agent` leaves pods running. The server runs only
  the control plane ([ADR 0013](./0013-k3s-server-sqlite-control-plane-only.md)),
  so a server restart only pauses the API.

## Decision

* A systemd timer on every node, installed by the `k3s-cert-renew` role in
  [metal/](../../metal/roles/k3s-cert-renew/), checks every certificate k3s
  keeps on the node weekly, CAs aside, and on the server also the one the API
  serves on port 6443. If any expires within 60 days, it restarts k3s and
  checks that all of them now have more than 60 days left. They can drift
  apart: a restart renews only the ones inside k3s's window, and the live
  cluster's API certificate expires 4 months before the rest, apparently
  renewed by k3s while it ran.
* The server checks on Monday, the agents on Tuesday at random times within
  3 hours, so the server is renewed first and the agents don't restart
  together.
* Rejected: `k3s certificate rotate` on a schedule (it needs k3s stopped
  anyway, and replaces certificates that are still fine), and a calendar
  reminder (it's what failed).

## Consequences

* 60 days is inside k3s's renewal window, so each restart renews, and there
  are about 8 weekly tries before a certificate expires.
* A failed renewal shows only as a failed `k3s-cert-renew.service` and in
  `just k8s-report`. Nothing alerts.
* The workstation's kubeconfig holds its own copy of the admin certificate.
  `just metal-fetch-kubeconfig` fetches it again when it expires within 60
  days.
* The CA certificates last 10 years and aren't renewed by this.
* The live production cluster doesn't have the timer until the cutover (#27):
  its state isn't in B2 (#49). Its certificates expire 2027-12-07.
