# B2: create the OpenTofu state bucket and key

**When:** setting up OpenTofu state from nothing, such as for a new B2
account. Also any time to check that the bucket and key still match what's
expected. The expected settings are the constants at the top of
[`scripts/b2-state-bucket.py`](../../scripts/b2-state-bucket.py). The facts
are in [Backblaze B2](../systems/backblaze-b2.md).

## Before you start

* Have the B2 account's **master application key**, from the B2 web UI under
  Application Keys. Making a new master key invalidates the old one, so
  first check whether anything uses it, such as the TrueNAS Cloud Sync task
  ([TrueNAS backups](../systems/truenas.md#pool-primary)).
* The script asks for keys at the terminal and doesn't save them.
* `uv` has to be installed (the devcontainer has it).

## Steps

1. See where things stand. This changes nothing:

   ```shell
   just b2-state-bucket
   ```

   Log in with the master key. It lists each difference from the expected
   settings, and exits 1 if there are any errors.
2. Create or fix the bucket and the key:

   ```shell
   just b2-state-bucket --apply
   ```

   It asks before each change. Changing an existing bucket, or deleting a
   key, needs the name typed in.
3. Save the printed key ID and application key in the password manager
   entry **"Homelab OpenTofu state B2 key"**. They are shown only once.
4. Test the new key:

   ```shell
   just b2-state-bucket --test-key
   ```

   Log in with the **state key** this time. The `RESULT:` line says whether
   OpenTofu's lock file (`use_lockfile`) works on B2. Expect `NOT supported`
   (`501 NotImplemented`): state runs without locking
   ([ADR 0010](../decisions/0010-opentofu-state-in-b2.md)). If it says
   `supported`, B2 has added conditional writes, and locking can be turned
   on.

## Verify

* `just b2-state-bucket` prints `OK`, or only `WARNING` lines.
* `--test-key` prints no `ERROR` lines.
* Each warning names a key with no bucket limit. List those keys in
  [Backblaze B2](../systems/backblaze-b2.md#keys).

## If something goes wrong

* **The state key leaked, or is lost:** run `just b2-state-bucket
  --replace-key`. It deletes the key, after you type its name, and prints a
  new one. Update the password manager entry, and the gitignored file that
  holds it on each workstation. Old versions of the state are safe: the key
  can't delete them.
* **`--check` reports an error after setup:** something was changed by hand.
  Run `--apply` to put it back.
* **`--apply` fails to create the bucket because the name is taken:** B2
  bucket names are global. Pick another name in the script, and in every
  stack's backend config.
