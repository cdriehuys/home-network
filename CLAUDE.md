# Working in this repo

This repo is public. Never commit secrets, purchase details, or personal information.

## Git

- Do not run commands that change history: `commit`, `rebase`, `pull`, `merge`,
  `reset`, `cherry-pick`, `revert`, `push`, `am`, and similar. The owner runs
  these. `.claude/settings.json` also denies them.
- Commands that only change the staging area are fine: `git add`, `git rm`,
  `git mv`, `git restore --staged`.
- When work is ready, say it is ready to commit and suggest a commit message.
  Use the existing prefixes: `docs:`, `chore:`, `feat:`, `fix:`.

## GitHub issues

Planned work is tracked as issues in milestones (`M0`–`M3`). Large concerns are
epics, labeled `epic`. The relations should show what can be picked up now.

- **Parent:** epics group related work, but an issue doesn't need one. When a
  new issue belongs to an existing epic, add it as a sub-issue:
  `gh api -X POST repos/{owner}/{repo}/issues/<parent>/sub_issues -F sub_issue_id=<child id>`.
  This takes the issue's numeric `id` (`gh api repos/{owner}/{repo}/issues/<n> --jq .id`),
  not its number.
- **Blocked by:** when an issue can't start until another is done, record it as a
  dependency, not only in the issue body:
  `gh api -X POST repos/{owner}/{repo}/issues/<blocked>/dependencies/blocked_by -F issue_id=<blocking id>`.
- Before creating an issue, check whether an existing one already covers it. When you
  finish an issue, check whether any blocked issue is now ready to start.
- Issue bodies have three parts: **Context**, **Done when** (a checklist), and
  **Depends on**. That last part should match the blocked-by relations.

## Docs

Start at [docs/README.md](docs/README.md). Follow
[ADR 0001](docs/decisions/0001-documentation-structure.md) and
[ADR 0008](docs/decisions/0008-runbooks-for-tasks.md): one runbook per alert or task,
facts about each system go in `docs/systems/`, and choices go in numbered decision records.

Follow [ADR 0006](docs/decisions/0006-reference-docs-describe-the-present.md):
reference docs describe how things are now. Don't write about what was removed,
replaced or renamed ("Nomad is gone", "was 2 GB until …"): git history has that.
Incident and failure logs that are read together for patterns stay.
