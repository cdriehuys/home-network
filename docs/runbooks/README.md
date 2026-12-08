# Runbooks

One runbook per alert or symptom. Find what you're seeing, then follow the link.

| Alert / symptom | Source | Runbook |
|-----------------|--------|---------|
| Pool `Primary` state is DEGRADED | TrueNAS email | [TrueNAS pool degraded](./truenas-pool-degraded.md) |
| READ/WRITE errors or FAULTED disks, SMART clean | `zpool status` | [TrueNAS disk errors, SMART clean](./truenas-disk-errors-smart-clean.md) |
| Outside names fail to resolve, LAN names still work | Failing services | [DNS: external lookups fail](./dns-external-lookups-fail.md) |

## Writing a runbook

* Copy [`_template.md`](./_template.md) to `<system>-<condition>.md`.
* Keep it short and specific to one problem. Link to background material
  instead of copying it into the runbook.
* Add a row to the table above.
