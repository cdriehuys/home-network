# 0002: Drive inventory in the repo

**Date:** 2026-12-07
**Amended by:** [0003](./0003-inventory-working-drives-only.md) (working drives only)

## Context

Drive history was kept in a Google Sheet, separate from the runbooks. It
couldn't answer the question that mattered: are drives dying, or is a slot,
cable, HBA or power problem killing them? Answering that needs to know where
each drive was installed, over time. The repo is public.

## Decision

* Delete the sheet; the inventory lives in `docs/inventory/`.
* State the NAS can report (serial, slot, pool state, SMART counters) is
  **generated** by `scripts/truenas-disk-snapshot.sh` into `truenas-disks.md`.
  It's never hand-edited, so it can't go stale.
* Facts the NAS can't know (first use, retired, status, comments) are
  hand-kept in `drives.csv`. `scripts/check-drive-inventory.sh` flags drift
  between the two.
* History comes from git: commit a new snapshot at each event, with the
  reason in the commit message.
* No order numbers or merchants, because the repo is public.

## Consequences

* A commit is only as good as its message, and snapshots only exist when
  someone runs `just nas-snapshot`.
* Drives in other hosts are hand-kept only until they get a snapshot script.
