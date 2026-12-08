# TrueNAS

Reference facts for the NAS. Steps for fixing problems live in the
[runbooks](../runbooks/README.md); this page is what they link to.

* **Host:** `freenas.lan.qidux.com`
* **OS:** TrueNAS CORE (FreeBSD 13.1 base). Disks show up as `/dev/daN`.
* **Alerts:** email from TrueNAS
* **Diagnostics:** `just nas-report` collects pool, SMART, link and log data
  in one run ([script](../../scripts/truenas-disk-report.sh)).
* **NFS shares:** [NFS shares](#nfs-shares). `just nas-shares` prints the live
  settings.
* **Disks:** [inventory](../inventory/README.md). `just nas-snapshot`
  regenerates the list of attached disks; git history holds past snapshots.

## Pool `Primary`

* One RAIDZ2 vdev with 6 disks: any 2 can fail without data loss.
* **Backups:** Cloud Sync task "Backblaze Backup" pushes `/mnt/Primary` to
  Backblaze B2 every night at 03:38, in `SYNC` mode. It excludes `Media/` and
  one private path. That covers every NFS volume the apps use, plus the
  [Proxmox backups](./proxmox.md#backups). **Media isn't backed up.** It can be
  re-downloaded, but losing it would be painful. "Backblaze Restore" is a
  disabled pull task for restores. What each service relies on is in the
  [service inventory](../inventory/services.md).
* **Used by:** k8s NFS volumes in [`platform/storage.tf`](../../platform/storage.tf)
  (`/mnt/Primary/Media`, `/mnt/Primary/backups/media-downloaders`) and the
  private apps' data under `/mnt/Primary/applications`.
* **Spare:** keep one cold spare on hand: a drive with status `Storage` in
  [drives.csv](../inventory/drives.csv).

## NFS shares

The NAS was rebuilt in 2026 without a record of its share settings or dataset
permissions, so some came back wrong. This section is that record. Set shares
under **Sharing → Unix Shares (NFS) → Edit → Advanced Options**. On CORE a
share covers only its own dataset, not child datasets: a share's
subdirectories are covered only if they aren't datasets of their own.
`just nas-shares` prints the live settings.

Live on 2026-12-08:

| Share (dataset) | Clients | Maproot | Hosts | Permissions | Covers |
|-----------------|---------|---------|-------|-------------|--------|
| `/mnt/Primary/applications` | k8s nodes | `root:wheel` | 192.168.1.5–.8 | 755, owned by root, no ACL | The private apps' data. `registry/` is left from the registry dropped in #25. |
| `/mnt/Primary/backups` | k8s nodes | none (root squashed) | any | 777 with ACL | `media-downloaders/`, the *arr apps' scheduled backups |
| `/mnt/Primary/backups/proxmox` | Proxmox host | none (root squashed) | any | 777 with ACL. Files are written as uid 65534. | [Proxmox backups](./proxmox.md#backups) |
| `/mnt/Primary/Media` | k8s nodes; Nomad compute nodes until #35 | `root` | any | 777 with ACL | Media for sonarr, radarr and sabnzbd |
| `/mnt/Primary/nomad` | Nomad compute nodes | `root` | any | 777 with ACL | Nomad host volumes ([Nomad storage](./nomad.md#storage)). Removed with Nomad (#35). |

All are read-write, Mapall empty, and enabled.

**What a client needs:** a client that writes as root needs either Maproot
`root` or a directory it can write to as the squashed user (777, as on
`backups`). `applications` has no ACL and is 755. It got Maproot `root` for
the registry, which ran as root: without it, pushes failed with
`mkdir … permission denied` while pulls still worked (#29). The registry is
gone (#25); check what the private apps need before removing it. Give Maproot
`root` only to the hosts that need it: it gives them root on the dataset.

**Open to the whole LAN:** `Media` and `nomad` have Maproot `root` and no host
limit, so any machine on the LAN can mount them with root on the data. The
`backups` shares have no host limit either. TODO: limit each to the clients
in the table.

When a write to NFS fails, compare the share with this table and check the
directory's owner and mode from the client. Record any change here.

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
* **`zpool clear` doesn't always start a resilver.** On 2026-12-07 no
  resilver followed the clear. For da5 that was because the disk was still
  disabled (next item). After a clear, check the `scan:` line and confirm
  each disk is `ONLINE`. If no resilver ran, scrub.
* **A dropped disk stays dropped.** After `Invalidating pack` in the log,
  FreeBSD disables the disk until it's detected again. `zpool clear` leaves it
  FAULTED with 0/0/0 errors, and reads fail with "Device not configured".
  SMART still works. Fix: `camcontrol reprobe daN` (or reseat the disk, or
  reboot), then `zpool clear`.
* Logs rotate to `/var/log/messages.N.bz2`. Old errors need `bzgrep`.

## Incident history

Every drive failure, replacement or suspected hardware problem gets a row,
newest first. Retired drives are removed from the
[inventory](../inventory/README.md), so this table is the failure record.

| Date | What happened | Cause | Status |
|------|---------------|-------|--------|
| 2026-12-07 | da4 (JEJUBZHZ) and da5 (ZA20T1JR), slots 9 and 10 on the same connector, FAULTED together, leaving the pool with no redundancy. Log showed 60s timeouts, a reset, then the disks dropped. SMART, CRC and link counters were clean. | Unknown. Suspects: power to those disks, or the slot 8–11 connector. da4 showed heavy power-loss history (192 = 2275 vs 68 power cycles). | **Open.** da4 replaced with the spare (Toshiba, slot 8, which is on the same connector). da5 never came back after the drop: the kernel had disabled it ("Device not configured"), so `zpool clear` couldn't reopen it, and the pool had no redundancy during the Toshiba's resilver. Reseated da5 mid-resilver; it came back ONLINE, with its resilver deferred (`resilver_defer` is enabled). 2026-12-08: both resilvers and a scrub finished with 0 errors; pool ONLINE. **Monitoring:** close as "transient, cause unknown" if slots 8–11 stay clean until 2027-01-08; otherwise follow the [disk-errors runbook](../runbooks/truenas-disk-errors-smart-clean.md). |
| 2026-09-01 | JEKW3YJZ (WD100EMAZ) and ZJV4E5TJ (ST12000NM0127, failing SMART) retired the same day. | Unknown failure | Closed |
| 2025-10-26 | ZJV5JNK8 (ST12000NM0127) taken out of service; SMART checks failing by 2026-08-08. | SMART checks indicate mechanical failure | Closed |
| 2025-02-21 | ZA21AFNS (ST10000NM0016) died; ZA20T1JR went in. | Unknown symptoms | Closed |
| 2025-01-09 | ZA216ECC returned after read/write errors (12/366) in about 6 months. | Unknown. Same symptom as 2026-12-07; slot not recorded. | Closed |
| Before 2026-12 | Repeated read/write errors with clean SMART. Cables swapped once, no effect. | Probably the same as 2026-12-07 | Merged into the 2026-12-07 incident |
