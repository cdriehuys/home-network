# OpenTofu: restore an earlier state version

**When:** a stack's state in B2 is wrong or lost, for example after two runs
overlapped (there's no locking), a bad `state rm`, or a broken apply. B2
keeps each replaced or hidden version for 90 days
([Backblaze B2](../systems/backblaze-b2.md#opentofu-state-bucket)).

## Before you start

* `.env` has the state key and the passphrase
  ([Bootstrap from zero](../systems/kubernetes.md#bootstrap-from-zero), step 2).
  The passphrase must be the one the old version was written with.
* Nothing else is running against the stack.
* Restoring replaces the current state. Resources created after the old
  version aren't in it any more; import them or remove them by hand.

## Steps

The examples use the `tofu-hello` stack in workspace `hello`. The object is
`env:/<workspace>/<stack>/terraform.tfstate`, or `<stack>/terraform.tfstate`
for the default workspace.

1. List the versions, newest first, with their file IDs:

   ```shell
   just b2 ls --versions --long b2://cdriehuys-homelab-tofu-state/env:/hello/tofu-hello/
   ```

   `hide` rows are deletes. Pick the `upload` row from before the problem.
2. Download it into a scratch directory outside the repo. It's encrypted:

   ```shell
   mkdir -p /tmp/restore && just b2 file download b2id://<file id> /tmp/restore/terraform.tfstate
   ```

3. Decrypt it. `tofu state push` can't read an encrypted file, so read it
   with a copy of the stack that uses a local backend:

   ```shell
   cp tofu-hello/main.tf tofu-hello/.terraform.lock.hcl /tmp/restore/
   ```

   In `/tmp/restore/main.tf`, replace the `backend "s3"` block with
   `backend "local" {}`. Keep the `encryption` block. Then:

   ```shell
   set -a; source .env; set +a
   tofu -chdir=/tmp/restore init
   tofu -chdir=/tmp/restore show       # check it's the state you want
   (umask 077; tofu -chdir=/tmp/restore state pull > /tmp/restore/plain.tfstate)
   ```

4. Push it. `-force` is needed because its serial is older than the current
   state's. OpenTofu encrypts it again on the way to B2:

   ```shell
   just tofu tofu-hello workspace select hello
   just tofu tofu-hello state push -force /tmp/restore/plain.tfstate
   ```

5. Delete `/tmp/restore`. `plain.tfstate` holds the stack's secrets in plain
   text.

## Verify

* `just tofu tofu-hello plan` shows only the differences you expect.
* `just b2 ls --versions --long …` shows a new `upload` row.

## If something goes wrong

* **`decryption failed for all provided methods`:** the passphrase isn't the
  one that version was written with. Check the password manager entry's
  history.
* **The version you need is gone:** it was hidden or replaced more than 90
  days ago. Rebuild the state with `tofu import`.
