# Kubernetes: certificate renewal failed

**Alert:** healthchecks.io email that `<instance>-<host>-k3s-cert-renew` is
down. Either the weekly renewal on that node failed, or it sent nothing for 8
days.

## Impact

Nothing breaks yet. The timer restarts k3s when a certificate expires within
60 days, so there are weeks left. But if renewals keep failing, the
certificates expire and the API refuses every client, as in
[kubectl gets Unauthorized](./k8s-unauthorized.md). Fix it within the week.

## Triage

Run these on the node named in the check: `just ssh <host>` and `sudo -i`, or
`ssh root@pve.lan.qidux.com qm guest exec <VM ID> -- …`, with the ID from
`qm list`.

1. Open the check on healthchecks.io and read the last ping's body: the
   script's output and its exit status.
2. `journalctl -u k3s-cert-renew -n 50` shows the same, and anything from
   before the last ping.
3. If there's no recent ping: is the VM up, and is the timer running
   (`systemctl list-timers k3s-cert-renew.timer`)?
4. See how much time is left with the read-only commands in
   [kubectl gets Unauthorized](./k8s-unauthorized.md#triage), or
   `just k8s-report` from the workstation. Don't run the renewal script to
   look: it restarts k3s when a certificate is due.

## Fix

1. Fix what the output shows. Common causes:
   * **"Still expiring … after restarting":** k3s restarted but didn't
     renew. On the server, check whether it was still catching up on
     compaction (`journalctl -u k3s`); if so, wait for it and run the
     service again.
   * **The unit timed out:** k3s took more than 3 hours to start. Look at
     `journalctl -u k3s` or `journalctl -u k3s-agent`.
2. Run the renewal again: `systemctl start k3s-cert-renew`. On the server
   this may restart k3s and pause the API.
3. If the unit or timer is missing or wrong, run
   `just metal-configure --tags alerting`.

## Verify

* `journalctl -u k3s-cert-renew -n 20` ends with "nothing to do" or
  "Renewed".
* The check is green on healthchecks.io.

## Escalate

* **The certificates have already expired:** follow
  [kubectl gets Unauthorized](./k8s-unauthorized.md).
* **A certificate still isn't renewed after a restart:** rotate it by hand
  with `k3s certificate rotate`, as in the
  [k3s docs](https://docs.k3s.io/cli/certificate).
