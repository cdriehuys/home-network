# 0003: Inventory lists working drives only

**Date:** 2026-12-07
**Amends:** [0002](./0002-drive-inventory.md)

## Context

The first inventory commit kept every drive ever owned, including dead and
returned ones. Most rows were history, which made the current state harder to
read. Git already keeps that history.

## Decision

* `drives.csv` lists only drives that are installed, on the shelf as spares,
  or pulled and awaiting a decision (`In Use`, `Storage`, `Suspect`).
* When a drive dies or is returned, delete its row, add a row to the
  [TrueNAS incident history](../systems/truenas.md#incident-history), and
  commit with the reason. The incident history is the readable record of
  failures; `git log -S <serial>` has the full detail.
* The `Retired` column is dropped. A drive leaves the list when it's retired.
* The drift check is now `scripts/check-drive-inventory.py`, replacing the
  `.sh` version named in 0002. It reads columns by header name, so columns
  can change without breaking it.

## Consequences

* "How many drives have died?" is answered by the incident history, so a
  failure without an incident row is lost from view.
