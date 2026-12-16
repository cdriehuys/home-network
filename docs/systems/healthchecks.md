# healthchecks.io

Reference facts for the alerting service. Why it's used:
[ADR 0017](../decisions/0017-alerts-by-email-from-healthchecks-io.md). What to
do when an alert arrives: the [runbooks](../runbooks/README.md#alerts-and-symptoms).

* **What:** hosted [healthchecks.io](https://healthchecks.io), on the free
  plan (20 checks). One project for the homelab.
* **Alerts:** by email, through the project's email integration. A check
  emails when it reports a failure ("down") and when nothing arrives within
  its period plus its grace time (late, then "down").
* **API key:** the project's read-write key, in the password manager entry
  **"Homelab healthchecks.io API key"** and as `healthchecks_api_key` in
  [metal/group_vars/all/vault.yml](../../metal/group_vars/all/vault.yml).
  Ansible uses it to create and update checks. It can also delete them and
  read their ping URLs, so treat it like a password.

## Checks

| Check | Hosts | Runs | Alerts when | Runbook |
|-------|-------|------|-------------|---------|
| `k3s-compaction` | k3s server | Every 15 minutes | Compaction lag over 100,000 revisions, no `COMPACT` line for an hour, or no result for an hour | [Compaction behind](../runbooks/k8s-compaction-behind.md) |
| `k3s-cert-renew` | Every k3s node | Weekly | The renewal failed, or no result for 8 days | [Certificate renewal failed](../runbooks/k8s-cert-renew-failed.md) |

Each is named `<instance>-<host>-<check>`, e.g. `owl-owl-server-k3s-compaction`,
and tagged with the instance's name. The thresholds, periods and grace times
are role defaults in [metal/roles/](../../metal/roles/).

## How a check works

* The `healthchecks` role installs `curl` and `/usr/local/sbin/hc-ping`.
* A role adds a check by importing the role's `check` tasks with `hc_check`
  (the short name), `hc_desc`, `hc_timeout` and `hc_grace` (seconds). The
  task calls the API from the workstation with `unique: [name]`, which
  creates the check or updates the one with that name. It writes the ping
  URL to `/etc/healthchecks/<hc_check>.url` (mode `0600`) on the host.
  [k3s-compaction-check](../../metal/roles/k3s-compaction-check/) is the
  example to copy.
* The check's systemd unit runs
  `ExecStopPost=/usr/local/sbin/hc-ping <hc_check>`. It pings
  `<ping URL>/<exit status>`: 0 passes the check, anything else fails it. The
  body is the unit's output from that run, which the check's page on
  healthchecks.io shows.
* `hc-ping` always exits 0. A ping that doesn't arrive shows up as a late
  check.
* A new check stays `new` and never goes late until its first ping. On a new
  instance the cert-renew checks wait for the first weekly run. To arm them
  at once, run `systemctl start k3s-cert-renew` on each node after checking
  that no certificate is within 60 days, or it restarts k3s.
* To add the checks to a running instance without the rest of `site.yml`:
  `just metal-configure --tags alerting`.

## Setup

Done once, by hand:

1. Sign up at healthchecks.io and create a project. Check that the email
   integration is on under **Integrations**. New checks get every
   integration in the project.
2. Under **Settings → API Access**, create a read-write API key.
3. Save it in the password manager as "Homelab healthchecks.io API key", and
   add it to the vault with `ansible-vault edit metal/group_vars/all/vault.yml`:
   `healthchecks_api_key: <key>`.
