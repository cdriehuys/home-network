# TrueNAS

Reference facts for the NAS. Steps for fixing problems live in the
[runbooks](../runbooks/README.md); this page is what they link to.

* **Host:** `freenas.lan.qidux.com`
* **OS:** TrueNAS CORE (FreeBSD 13.1 base). Disks show up as `/dev/daN`.
* **Alerts:** email from TrueNAS
* **Diagnostics:** `just nas-report` collects pool, SMART, link and log data
  in one run ([script](../../scripts/truenas-disk-report.sh)).
* **Disks:** [inventory](../inventory/README.md). `just nas-snapshot`
  regenerates the list of attached disks; git history holds past snapshots.

## Pool `Primary`

* One RAIDZ2 vdev with 6 disks: any 2 can fail without data loss.
* **Backups:** essential data goes to Backblaze B2 (Cloud Sync task). **Media
  isn't backed up.** It can be re-downloaded, but losing it would be painful.
* **Used by:** k8s NFS volumes in [`platform/storage.tf`](../../platform/storage.tf)
  (`/mnt/Primary/Media`, `/mnt/Primary/backups/media-downloaders`) and the
  registry in [`apps/registry/pv.yaml`](../../apps/registry/pv.yaml).
* **Spare:** keep one cold spare on hand: a drive with status `Storage` in
  [drives.csv](../inventory/drives.csv).

## HBA

* LSI/Avago **SAS3224** (`mpr0`), firmware **09.00.100.00** (about 2015).
  TODO: update to P16 once the current incident is closed.
* Each HBA connector takes one breakout cable for 4 disks. The "slot" in
  kernel log lines (`mpr0: ... slot 9`) is the HBA port.
* `sas3ircu 0 display` fails with this firmware. Use `camcontrol devlist -v`
  and the boot log (`grep 'mpr0: Found device' /var/log/messages*`) instead.

## Physical layout

The disks themselves are tracked in the [inventory](../inventory/README.md).
This table is the part that doesn't change when disks do. Fill it in by
matching serials from the snapshot to the drive labels.

| HBA slot | Connector | Bay | Power lead |
|----------|-----------|-----|------------|
| 0–3 | TODO | TODO | TODO |
| 8–11 | TODO | TODO | TODO |

## Quirks

* **Swap lives on the data disks** (`swap0`/`swap1` are mirrors of `daNp1`).
  If a disk drops out while swap is in use, the whole NAS can hang.
* **`zpool clear` doesn't always start a resilver.** On 2026-12-07 it brought
  both faulted disks back with no resilver, so writes they had missed were
  never copied to them. After a clear, check the `scan:` line, and scrub if
  no resilver ran.
* Logs rotate to `/var/log/messages.N.bz2`. Old errors need `bzgrep`.

## Incident history

| Date | What happened | Cause | Status |
|------|---------------|-------|--------|
| 2026-12-07 | da4 (JEJUBZHZ) and da5 (ZA20T1JR), slots 9 and 10 on the same connector, FAULTED together, leaving the pool with no redundancy. Log showed 60s timeouts, a reset, then the disks dropped. SMART, CRC and link counters were clean. | Unknown. Suspects: power to those disks, or the slot 8–11 connector. da4 showed heavy power-loss history (192 = 2275 vs 68 power cycles). | **Open.** da4 replaced with the spare; scrub needed after the resilver. Watch whether da5 or the spare picks up errors. |
| 2025-01-09 | ZA216ECC returned after read/write errors (12/366) in about 6 months. | Unknown. Same symptom as 2026-12-07; slot not recorded. | Closed |
| Before 2026-12 | Repeated read/write errors with clean SMART. Cables swapped once, no effect. | Probably the same as 2026-12-07 | Merged into the 2026-12-07 incident |
