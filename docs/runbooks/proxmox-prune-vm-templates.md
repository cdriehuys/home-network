# Proxmox: delete unused VM templates

**When:** after an instance moves to a new template and its agents are
replaced ([Kubernetes: replace an agent](./k8s-replace-agent.md)), or after
test builds with `just create-vm-template`. Every build leaves a template on
the host, and nothing else deletes them. No schedule.

## Before you start

* `.env` loaded (`just` does it) and root SSH to `pve.lan.qidux.com`.
  `TF_WORKSPACE` doesn't matter: the script reads every `metal/` workspace.
* `tofu -chdir=metal init` has run on this machine, so the workspaces can
  be read.
* A template is in use if a `metal/` workspace's state, the default in
  [metal/vars.tf](../../metal/vars.tf), or a `metal/<instance>.tfvars` names
  it. Commit or discard a `vm_template` change you don't want counted.
* VMs are full clones, so deleting a template doesn't touch VMs cloned from
  it. A deleted template can't be brought back: it would be a new build with
  a new name.

## Steps

1. List the templates. This changes nothing:

   ```shell
   just pve-prune-templates
   ```

   **Templates in use** shows what names each one. **Templates no instance
   uses** are the ones it would delete.
2. Delete them, answering `y` for each one you're sure about:

   ```shell
   just pve-prune-templates --delete
   ```

   It runs `qm destroy` on the host for each `y`. Anything else keeps it.

## Verify

* `just pve-prune-templates` reports `0` templates no instance uses (or only
  the ones you kept).
* `just tofu metal plan -var-file=<instance>.tfvars` still passes for each
  instance.

## If something goes wrong

* **"Workspace … has no vm_template output":** that workspace's state is
  from before the output existed. Apply it once with `just metal-provision`
  and that `TF_WORKSPACE`, then run again. The script deletes nothing until
  every workspace can be read.
* **"warning: no template named …":** an instance or the default names a
  template that isn't on the host, so that instance's plan fails. Build one
  ([Proxmox: build a VM template](./proxmox-build-vm-template.md)) and set
  `vm_template` to its name.
* **`qm destroy` fails with "VM is locked":** a clone or backup is using the
  template. Wait for it to finish (`qm config <id> | grep lock`), then run
  again.
