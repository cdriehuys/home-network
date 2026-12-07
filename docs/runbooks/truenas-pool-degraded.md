# TrueNAS: pool degraded

**Alert:** TrueNAS email saying pool `Primary` state is DEGRADED.
**Host:** `freenas.lan.qidux.com`. Layout, quirks and history are on the
[TrueNAS reference page](../systems/truenas.md).

> **Unsure what's wrong? Replace the disk with the most errors with the
> cold spare.** A spare costs a few hundred dollars; losing the pool costs
> much more. Finding the cause can come later.

This runbook has two phases. **Phase 1** protects the pool and is the same
every time. **Phase 2** finds the cause and can take days.

## Phase 1: Stabilize

### 1. How urgent is it?
```shell
zpool status -v Primary
```
`Primary` is RAIDZ2 (6 disks, survives 2 failures). Count the disks that
aren't `ONLINE`:

* **1 disk:** one disk of redundancy left. Act within days.
* **2 disks:** **no redundancy left. Act today.** One more problem means data loss.

### 2. Reduce the risk
* Check that the last **B2 Cloud Sync** succeeded (Data Protection → Cloud
  Sync Tasks). Media isn't backed up.
* With 2 disks out: pause the downloaders (sabnzbd, radarr, sonarr) and
  don't start a scrub.

### 3. Try to bring the disks back
```shell
zpool clear Primary
zpool status Primary
```
**Check the `scan:` line.** It should show a resilver from today. If it still
shows an old scrub, no resilver ran: the disk is back but missing recent
writes. Scrub after step 4 to fix that.

**Still FAULTED with 0/0/0 errors?** FreeBSD may have disabled the disk (see
the [quirks](../systems/truenas.md#quirks)). Check with
`dd if=/dev/daN of=/dev/null bs=1m count=100`. If that fails with "Device not
configured", run `camcontrol reprobe daN`, then `zpool clear` again. If the
reprobe doesn't work, reseat the disk or reboot.

If errors start climbing on the disk again, it isn't fixed. Go to step 4.

### 4. Replace the disk with the most errors
1. Run `just nas-snapshot` and commit it ("daN faulting, about to replace")
   to record the disk's final state.
2. UI → pool status → disk → **Offline** (`zpool offline Primary <gptid>`).
3. Swap in the spare (power down if the chassis isn't hot-swap). If you
   suspect the slot, use a bay on a different connector or power lead.
4. UI → pool status → offlined disk → **Replace**, then pick the new disk.
5. Wait for the resilver to finish (`zpool status Primary`).

### 5. Verify
```shell
zpool scrub Primary     # about 4h
zpool status Primary
```
The pool should be `ONLINE` with 0 errors once the scrub finishes. Repaired
bytes on a disk that had been out are fine. **New** errors mean the problem
isn't solved; go to Phase 2.

## Phase 2: Find the cause

* SMART shows clear problems (reallocated or pending sectors, failed self-test):
  the disk was bad, so you're done.
* SMART is clean, or several disks failed together:
  [Disk errors with clean SMART](./truenas-disk-errors-smart-clean.md).

## Follow-up
* Run `just nas-snapshot`, update [drives.csv](../inventory/drives.csv) as
  the check asks, and commit with the reason.
* No drive left with status `Storage`? Order a new cold spare.
* Add a row to the [incident history](../systems/truenas.md#incident-history).
* Test the removed disk on another machine (long SMART test). Keep it as a
  spare (`Storage`), or RMA/retire it: remove its row from drives.csv.
