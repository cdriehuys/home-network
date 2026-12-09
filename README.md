# Home Network

Code and docs for the home network and homelab.

**Documentation:** start at [`docs/`](./docs/README.md). It has runbooks for
alerts and tasks, facts about each system, the hosts and services inventory,
the reasoning behind decisions, and the [history](./docs/history/README.md) of
the setup.

## Layout

Infrastructure is managed in three layers:

1. **Metal:** The metal layer deals with getting hardware from its initial state
   to a consistent baseline. Aspects like security hardening or setting up a
   standard provisioning account.
2. **Platform:** The platform layer deals with transforming bespoke machines
   into a Platform-as-a-Service (PaaS) layer that applications can be built on
   without worrying too much about the underlying hardware.
3. **Apps:** These are the functional workloads that I actually want to run. In
   an ideal world, this layer is completely abstracted from the hardware and
   could run just as well on an AWS-managed Kubernetes cluster as it does in my
   homelab environment.

The infrastructure is provisioned layer by layer. Each one is its own Terraform
root and has a `just` recipe of the same name. Run them in order. Each layer needs the one before it.

1. **Metal** (`just metal`): Packer builds a Debian VM template on the
   Proxmox host. Terraform clones it into the k3s server and agent VMs, then
   Ansible installs k3s on them and fetches the kubeconfig.
2. **Platform** (`just platform`): what every app relies on, installed into
   the bare cluster: the Cilium network, cert-manager and the wildcard
   certificate, storage (NFS volumes and the Proxmox CSI driver), and Argo CD.
3. **Apps** (`just apps`): each app is a folder of Kubernetes manifests under
   `apps/`, listed in [`apps/vars.tf`](./apps/vars.tf). Terraform registers
   one Argo CD application for each, and from then on Argo CD deploys the
   manifests and keeps the cluster in sync with git.

The Kubernetes systems page has the
[full bootstrap order](./docs/systems/kubernetes.md#bootstrap-from-zero).

* [`metal/`](./metal/README.md): Proxmox VM templates (Packer) and VMs (Terraform)
* [`platform/`](./platform/): the Kubernetes cluster's platform components
* [`apps/`](./apps/): the apps Argo CD deploys to the cluster
* [`provisioning/`](./provisioning/README.md): Ansible for the Raspberry Pis
* [`scripts/`](./scripts/): diagnostics and maintenance, run through `just`

## Something broken?

See the [runbooks](./docs/runbooks/README.md).
