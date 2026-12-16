# Kubernetes: datastore compaction behind

**Alert:** healthchecks.io email that `<instance>-<instance>-server-k3s-compaction`
is down. Either the check failed (the email's last ping says `FAIL:` and why),
or it sent nothing for an hour.

## Impact

kine isn't deleting old revisions from the k3s datastore. Nothing breaks at
once, but the file grows, queries slow down, and the longer it runs the
longer a restart takes to catch up: after 76 days it took an hour
([quirks](../systems/kubernetes.md#quirks)). Fix it within a day or two.

If the check sent nothing, the server VM, its timer or the check itself is
broken, and nothing is watching compaction.

## Triage

Run these on the server as root: `just ssh <instance>-server` and `sudo -i`,
or `ssh root@pve.lan.qidux.com qm guest exec <server VM ID> -- …`, with the ID
from `qm list`.

1. Open the check on healthchecks.io and read the last ping's body. It gives
   the lag, the last `COMPACT` line and the reason.
2. If there's no recent ping:
   * Is the VM up? `qm list` on the Proxmox host.
   * Is the timer running? `systemctl list-timers k3s-compaction-check.timer`
   * Did the check run and fail to ping? `journalctl -u k3s-compaction-check -n 50`.
     `hc-ping: ping … failed` means the server can't reach healthchecks.io.
3. Run the check by hand: `/usr/local/sbin/k3s-compaction-check`.
4. Look at compaction directly: `journalctl -u k3s --since -1h | grep COMPACT`.
   Healthy, there's a pass every 5 minutes. `just k8s-report` from the
   workstation also shows the lag and the file size.

## Fix

**Compaction stopped** (no `COMPACT` lines, lag growing):

1. `systemctl restart k3s`, then follow `journalctl -u k3s -f`. k3s works
   through the backlog before the API answers, which can take an hour with a
   large lag. Don't interrupt it. Pods keep running; only the API is down.
2. When the lag is back to about 1,000, check the file size. If `state.db`
   is much larger than its live rows, [shrink the datastore](./k8s-vacuum-datastore.md).

**The check didn't report:**

1. Start the VM, or `systemctl enable --now k3s-compaction-check.timer`. If
   the files are missing or wrong, run `just metal-configure --tags alerting`.
2. If the server can't reach healthchecks.io, fix its network or DNS first
   ([DNS: external lookups fail](./dns-external-lookups-fail.md)).

## Verify

* `systemctl start k3s-compaction-check`, then
  `journalctl -u k3s-compaction-check -n 20` shows `OK`.
* The check is green on healthchecks.io.

## Escalate

* **Compaction doesn't start again after a restart:** save
  `journalctl -u k3s --since -1h` for later. If the API stays down, restore
  the server VM from the nightly backup in the Proxmox UI.
* **The lag is high but `COMPACT` lines keep coming:** kine is compacting
  more slowly than revisions arrive. Find out what's writing with the key
  counts in `just k8s-report`, and raise `k3s_compaction_max_lag` only once
  it's understood.
