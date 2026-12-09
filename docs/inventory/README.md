# Inventory

| File | What | Maintained by |
|------|------|---------------|
| [truenas-disks.md](./truenas-disks.md) | Disks attached to the NAS right now: serial, slot, pool state, errors, SMART counters | Generated: `just nas-snapshot` |
| [drives.csv](./drives.csv) | Working drives (installed, spare, or pulled pending a decision): host, first use, status, comments | Hand-edited |
| [services.md](./services.md) | The network and hosts, and every service: platform, where it runs, where its data lives, whether it's backed up | Hand-edited |

The generated file covers everything the NAS can report. The CSV holds only
what the NAS can't know. `just nas-snapshot` checks that the two agree.

## When something changes

A service was added, moved or dropped: update [services.md](./services.md) in
the same change.

Disk died, swapped, moved bays, or just a periodic check:

1. `just nas-snapshot`
2. Fix anything the check reports in `drives.csv`.
   * **Status:** `In Use`, `Suspect` (in use or pulled, under watch), `Storage` (spare)
   * **Host:** `freenas`, another host, or empty if it's not installed anywhere
   * **Dead or returned:** delete the row and add a row to the
     [incident history](../systems/truenas.md#incident-history).
3. Commit both files. **The commit message is the history**, so say why,
   e.g. "da4 faulted, replaced with spare" or "swap bays 9/10 to test cable".

## Reading the history

```shell
git log -p -- docs/inventory/truenas-disks.md   # every snapshot, with reasons
git log -p -S ZA20T1JR -- docs/inventory/       # one drive's story, even after removal
```

## Spares

A drive with status `Storage` is a cold spare. If there isn't one, buy one.

Order numbers and merchants aren't recorded here because the repo is public.
