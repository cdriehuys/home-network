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
| S3 endpoint | TODO: printed by `just b2-state-bucket` |
| Old versions | Kept 90 days after they're replaced or hidden (lifecycle rule `daysFromHidingToDeleting: 90`) |
| Encryption at rest | SSE-B2 (AES256), the bucket default. State is also encrypted by OpenTofu on the client. |
| Setup | [Runbook](../runbooks/b2-create-state-bucket.md) |

## Keys

| Key | Limited to | Capabilities | Stored in |
|-----|-----------|--------------|-----------|
| `opentofu-state` | The state bucket, no prefix, no expiry | `listBuckets`, `listFiles`, `readFiles`, `writeFiles` | Password manager: "Homelab OpenTofu state B2 key" |

The state key has no `deleteFiles`, so it can't remove old versions of the
state ([ADR 0010](../decisions/0010-opentofu-state-in-b2.md)).

TODO: list the keys with no bucket limit that `just b2-state-bucket` warns
about, such as the one TrueNAS uses. They can read the state bucket too.
