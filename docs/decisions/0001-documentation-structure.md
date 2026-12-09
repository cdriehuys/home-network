# 0001: Documentation structure

**Date:** 2026-12-07

**Superseded by:** [ADR 0008](./0008-runbooks-for-tasks.md), for runbook scope.

## Context

Docs were spread across the root README and per-directory READMEs, and there
were no runbooks. The goal is to open the repo, find the docs, and get to a
runbook quickly.

## Decision

* All general docs go under `docs/`, which starts with an index
  (`docs/README.md`). The root README links to it.
* `docs/runbooks/`: one short runbook per alert or symptom, named
  `<system>-<condition>.md`, listed in the runbooks index. A runbook links to
  background material instead of including it.
* `docs/decisions/`: numbered, dated decision records like this one.
* Per-directory READMEs stay next to the code they describe and are linked
  from the docs index.
* Plain Markdown with relative links. No site generator.
* Add a new section under `docs/` only when the first doc that needs it exists.

## Consequences

* There's one entry point, and each index is one hop from the next.
* Each new runbook means adding a row to the runbooks index.
