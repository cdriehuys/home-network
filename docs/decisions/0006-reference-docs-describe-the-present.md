# 0006: Reference docs describe the present

**Date:** 2026-12-09

Extends [0001](./0001-documentation-structure.md).

## Context

Reference pages had collected notes about things that no longer exist, such
as "it is the only platform: Nomad was decommissioned", "was 2 GB until …" and
"moved from Nomad in #32". They make pages longer and harder to scan, and
git history and the issues already record them.

## Decision

* Reference docs (`systems/`, `inventory/`, runbooks, the indexes and the
  READMEs next to code) describe how things are now. Don't mention what was
  removed, replaced or renamed, or when something changed.
* When a past event explains a current fact, state the fact and give the
  reason briefly: "needs 4 GB: with 2 GB, k3s ran out of memory on restart".
* Something that still exists stays, even if it's left over from older
  setups. Examples: old backups on the NAS, or a cleanup task the playbooks
  still run.
* History that's worth reading together to find patterns stays. Examples:
  the TrueNAS failure log and the drive history in the inventory.
* Decision records are history by nature and aren't edited.

## Consequences

* To find out how something used to be, read the git history or the issues.
* When something is removed, delete its mentions from the reference docs.
  Don't write a note saying that it was removed.
