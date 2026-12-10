# 0010: OpenTofu, with state in Backblaze B2

**Date:** 2026-12-10

## Context

The `metal`, `platform` and `apps` stacks keep their state in Terraform
Cloud. When Terraform Cloud is down, none of them can plan or apply, and
that includes `metal`, where a rebuild starts (#45). The state also holds
secrets in plain text, such as the VM provisioning key in `metal`. Keeping
state on the NAS would make the NAS something every rebuild depends on.

## Decision

* **Tool:** OpenTofu. It runs the existing code and providers, and it
  encrypts state and plans on the client.
* **Storage:** a Backblaze B2 bucket, used through the `s3` backend. B2 is
  off-site and fails independently of the house. The bucket is private and
  keeps old versions of each file for 90 days, so an earlier state can be
  restored. B2 also encrypts it at rest (SSE-B2).
* **Access:** one application key, limited to that bucket, with
  `listBuckets`, `listFiles`, `readFiles` and `writeFiles`. It has no
  `deleteFiles`. Through the S3 API, deleting a file without a version ID
  only hides it, which `writeFiles` allows. So a leaked key can't erase the
  old versions.
* **Runs:** locally, from the devcontainer.
* **Locking:** none. OpenTofu's `use_lockfile` writes the lock file with
  `If-None-Match: *`, and B2's S3 API answers that with `501 NotImplemented`
  (`just b2-state-bucket --test-key`). The `s3` backend's other lock needs
  DynamoDB. There is one operator, so two runs at the same time are unlikely.

[`scripts/b2-state-bucket.py`](../../scripts/b2-state-bucket.py) holds the
expected bucket and key settings, and checks the real ones against them.

## Consequences

* The B2 key and the state passphrase are needed on every machine that runs
  OpenTofu. They are kept in the password manager, not in the repo or on the
  NAS.
* Losing the passphrase makes the state unreadable. It can't be recovered
  from B2.
* B2 is now needed for rebuilds, not only for backups.
* Old state versions are gone 90 days after they're replaced.
* Nothing stops two runs against the same stack at once. Only one should run
  at a time; if two overlap, an earlier state version can be restored from
  B2. If B2 adds conditional writes, `--test-key` reports it, and
  `use_lockfile = true` can be turned on.
