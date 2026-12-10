# Backblaze B2

Reference facts for the Backblaze B2 account. Steps live in the
[runbooks](../runbooks/README.md).

* **Used for:** off-site backups of the NAS ([TrueNAS
  backups](./truenas.md#pool-primary)), and OpenTofu state
  ([ADR 0010](../decisions/0010-opentofu-state-in-b2.md)).
* **Checks:** `just b2-state-bucket` compares the state bucket and its keys
  with the expected settings. It's read-only.

## OpenTofu state bucket

The settings below are constants in
[`scripts/b2-state-bucket.py`](../../scripts/b2-state-bucket.py). The script
is the source of truth; this table lists them so they can be found.

| Setting | Value |
|---------|-------|
| Name | `cdriehuys-homelab-tofu-state` |
| Type | `allPrivate` |
| S3 endpoint | `https://s3.us-west-002.backblazeb2.com` (region `us-west-002`) |
| Locking | None: B2 doesn't support conditional writes, so OpenTofu's `use_lockfile` can't work ([ADR 0010](../decisions/0010-opentofu-state-in-b2.md)) |
| Old versions | Kept 90 days after they're replaced or hidden (lifecycle rule `daysFromHidingToDeleting: 90`) |
| Encryption at rest | SSE-B2 (AES256), the bucket default. State is also encrypted by OpenTofu on the client. |
| Setup | [Runbook](../runbooks/b2-create-state-bucket.md) |
| Object names | `<stack>/terraform.tfstate` for the default workspace, `env:/<workspace>/<stack>/terraform.tfstate` for others |
| Restore an old version | [Runbook](../runbooks/tofu-restore-state-version.md) |

[`tofu-hello/`](../../tofu-hello/main.tf) is the smallest stack that uses
the bucket. Its `backend "s3"` and `encryption` blocks hold the settings B2
needs, and the other stacks copy them. State and plans are encrypted with a
`pbkdf2` passphrase (`aes_gcm`, `enforced = true`), from the password manager
entry **"Homelab OpenTofu state passphrase"**. On a workstation, the key and
the passphrase go in `.env` ([`.env.example`](../../.env.example)), which
`just` loads. `just tofu <dir> …` runs `tofu` with them, and `just b2 …` runs
the B2 CLI with the state key.

## Keys

| Key | Limited to | Capabilities | Stored in |
|-----|-----------|--------------|-----------|
| `opentofu-state` | The state bucket, no prefix, no expiry | `listBuckets`, `listFiles`, `readFiles`, `writeFiles` | Password manager: "Homelab OpenTofu state B2 key" |

The state key has no `deleteFiles`, so it can't remove old versions of the
state ([ADR 0010](../decisions/0010-opentofu-state-in-b2.md)).

Every other application key is limited to another bucket, so only the master
key and the state key can reach the state bucket. `just b2-state-bucket`
warns about any key with no bucket limit.

## S3 API behavior

Found with `just b2-state-bucket --test-key`:

* Writes with `If-None-Match: *` (conditional writes) fail with
  `501 NotImplemented`.
* `DeleteObject` without a version ID hides the file and keeps its versions.
  It needs only `writeFiles`.
* A key limited to one bucket can't call `ListBuckets` without
  `listAllBucketNames`. OpenTofu doesn't need it.
* Error responses have no reason phrase in the status line
  (`HTTP/1.1 403 `). botocore can't parse that after sending
  `Expect: 100-continue`, so the test script doesn't send that header.
