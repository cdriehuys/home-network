# TrueNAS: disk errors with clean SMART

**Symptom:** `zpool status` shows READ/WRITE errors or FAULTED disks, but
SMART says the disks are healthy.

**First:** if the pool is degraded, follow
[TrueNAS pool degraded](./truenas-pool-degraded.md) until redundancy is back.
This runbook finds the cause, and that can wait until the pool is safe.

Background: [TrueNAS reference page](../systems/truenas.md) (physical layout,
past incidents) and [inventory](../inventory/README.md).

## 1. Collect data

From the repo:
```shell
just nas-report      # full diagnostics -> nas-report.txt
just nas-snapshot    # refresh the inventory snapshot
```
`git diff docs/inventory/truenas-disks.md` shows which counters moved since
the last snapshot (SMART 192 rising suggests power). Check the
[incident history](../systems/truenas.md#incident-history) and
`git log -p -S <serial> -- docs/inventory/` for a repeat.

## 2. Read the log signature

Look at the "Log hits per disk" and "Last 40 matching log lines" sections of
the report.

| You see | It means | Do |
|---------|----------|----|
| `Command timeout` → abort → `UNIT ATTENTION asc:29,0` → `Invalidating pack` | The disk stopped responding and was reset | Step 3 |
| `Medium Error` / `Unrecovered read`, or SMART 5/197/198 rising | The disk is failing | Replace it ([pool degraded](./truenas-pool-degraded.md)) |
| SMART 199 (CRC) or `sataphy` R_ERR/CRC counts rising | Cable or backplane | Replace that breakout cable |
| Errors in `zpool status` but no log hits | The errors are older than the retained logs | Clear, watch, and run the report right after the next error |

## 3. Disk went silent: find out what's shared

Several disks failing together point to something they share. A single disk
failing could be anything.

* **Connector:** the disks have HBA slots in the same group of 4 (0–3, 4–7, 8–11 …).
* **Power:** SMART 192 rose since the last snapshot, or is far higher than
  the power-cycle count (12). Check the power path for shared splitters or
  Molex adapters.
* **Settings:** check *HDD Standby* in the UI (Storage → Disks). It should be
  Always On, the same as the healthy disks.

## 4. Swap test

Change one thing at a time. Before each round run `zpool clear Primary`,
put load on the pool, then run `just nas-snapshot` and commit it with what
you changed ("moved slot 8–11 cable to connector 2"). The commits become
the test log.

| Round | Change | Errors stop → | Errors continue → |
|-------|--------|---------------|-------------------|
| A | Move the breakout cable to an unused HBA connector | Bad HBA port | Go to B |
| B | Use a new breakout cable | Bad cable | Go to C |
| C | Move the disks to a different power lead | Power | Disks: replace one at a time |

If the errors follow the disk to a new slot, the disk is the problem. If they
stay with the slot, the slot, its cable or its power is.

## 5. Record it

Add a row to the incident history on the
[reference page](../systems/truenas.md#incident-history), even when the cause
is still unknown. Mark it **Open** and say what's being watched.

## Still stuck?

Replace the disk with the most errors with the spare, record what you've
ruled out, and run the report again after the next error. Not knowing the
cause doesn't mean waiting.
