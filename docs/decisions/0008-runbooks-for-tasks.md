# 0008: Runbooks also cover routine tasks

**Date:** 2026-12-09

Supersedes the runbook scope in [ADR 0001](./0001-documentation-structure.md).

## Context

ADR 0001 made runbooks one per alert or symptom. Some procedures aren't
answers to an alert: they're tasks done on purpose, now and then, such as
pruning unused Kubernetes volumes. Their steps ended up on the systems pages,
which ADR 0001 keeps for facts.

## Decision

* A runbook covers one alert, symptom **or task**. Task runbooks are named
  `<system>-<task>.md` and start from
  [`_task-template.md`](../runbooks/_task-template.md).
* The runbooks index has a table for alerts and symptoms and one for tasks.
* Systems pages keep the facts and link to the runbook for the steps.

## Consequences

* The rest of ADR 0001 stands: one short runbook each, linked from its index.
* Steps already written into systems pages move to runbooks when they're next
  touched.
