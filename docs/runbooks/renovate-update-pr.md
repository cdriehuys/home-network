# Renovate: apply an update PR

**When:** Renovate opens a PR, labeled `dependencies`, on Saturday mornings.
The [Dependency Dashboard](https://github.com/cdriehuys/home-network/issues?q=is%3Aissue+is%3Aopen+%22Dependency+Dashboard%22)
issue lists every pending update, including the ones waiting for approval
([ADR 0018](../decisions/0018-renovate-for-dependency-updates.md)).

## Before you start

* Read the release notes that Renovate links in the PR. For a major version,
  look for breaking changes and required migration steps.
* If the version also appears in a systems page, such as the
  [platform components](../systems/kubernetes.md#platform-components) table,
  push a commit to the PR's branch that updates the page. Renovate stops
  rebasing a PR once someone else commits to it.
* A PR that changes only image digests means the same versions were rebuilt,
  usually for base image updates. There are no release notes to read.
* For sealed-secrets, check that the image version in
  [values.yaml](../../apps/sealed-secrets/values.yaml) is the new chart's
  `appVersion`: the pin overrides the chart's own.
* Merging a change under `apps/` deploys it. Every other change needs the
  step below.

## Steps

1. Merge the PR. Then apply it according to where the change is:

   | Change in | Apply it |
   |-----------|----------|
   | `apps/**` | Nothing more: Argo CD syncs `HEAD`. Watch the app in Argo CD. |
   | `platform/**` (Cilium, Argo CD, cert-manager, reflector, CSI drivers, providers) | `just platform` with `TF_WORKSPACE` set. Read the plan before you accept it. For Argo CD, also bump `ARGOCD_VERSION` in [.devcontainer/Dockerfile](../../.devcontainer/Dockerfile) to the chart's `appVersion`. |
   | `metal/main.tf`, `metal/.terraform.lock.hcl` (providers) | `just metal-provision`. The plan should show no changes. |
   | `k3s_version` in [k3s.yml](../../metal/group_vars/all/k3s.yml) | [Kubernetes: upgrade k3s](./k8s-upgrade-k3s.md). |
   | `requirements.yml` | `ansible-galaxy install -r requirements.yml --force`, then run the playbooks that use it on a [throwaway instance](./k8s-throwaway-instance.md) before the live one. `artis3n.tailscale` runs only on the DNS Pis: from `provisioning/`, run `ansible-playbook -i inventory.yml dns.yml --limit 192.168.1.2`, check that DNS and Tailscale work on it, then repeat for `192.168.1.3`. |
   | Debian ISO in [debian.variables.pkr.hcl](../../metal/packer/debian.variables.pkr.hcl) | Before merging, set `iso_checksum` to the ISO's line in `SHA256SUMS` next to it. Then [build a VM template](./proxmox-build-vm-template.md) and [move each agent to it](./k8s-replace-agent.md). |
   | `.devcontainer/**` | Rebuild the container. The build fails if a download doesn't match its published checksum. |
   | `pyproject.toml`, `uv.lock` | `uv sync`. |

## Verify

* `kubectl -n argocd get applications`: every app `Synced` and `Healthy`.
* For `platform/` and `metal/`, a second `tofu plan` shows no changes.
* The PR is gone from the dashboard's open list.

## If something goes wrong

* **An app breaks after a merge:** revert the merge commit. Argo CD syncs
  the old version back. Data an app already migrated may not work with the
  old version: restore its volume
  ([Kubernetes: restore a volume from backup](./k8s-restore-volume-from-backup.md)).
* **Renovate PR is wrong or unwanted:** close it. Renovate doesn't open it
  again for that version. To skip a dependency for good, add an
  `ignoreDeps` or `packageRules` entry in [renovate.json](../../renovate.json).
* **A pin is missing from the dashboard:** its format isn't read. Add a
  `# renovate: datasource=<datasource> depName=<name>` comment on the line
  above it, in a file the regex manager in `renovate.json` reads.
