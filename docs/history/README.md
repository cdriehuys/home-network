# History

How the homelab got to where it is, one era at a time, newest first. This is
background reading. For how things are now, see the [systems pages](../systems/)
and the [inventory](../inventory/README.md).

## The Kubernetes era (2024–present)

*Current facts and the bootstrap order are on the
[Kubernetes systems page](../systems/kubernetes.md).*

**Components:**

* One Proxmox node
  * One K3s server
  * Three K3s agents
* Argo CD for workloads

I wanted to try out Kubernetes since I hadn't used it in a while, and it's a
much more popular platform than Nomad. I also took this opportunity to add more
automation when spinning up VMs.

Proxmox templates are now automatically provisioned through Packer, and VMs are
provisioned through Terraform. Shifting to VM templates for base configuration
greatly cut down the provisioning time. Instead of always running the Ansible
tasks to provision from scratch, those tasks are mainly handled during template
creation, and the typical provisioning process is much shorter.

## The Nomad era (2023–2026)

**Components:**

* One Proxmox node
  * 3 Consul servers
  * 2 Vault servers
  * 3 Nomad servers
  * 2 Nomad compute nodes

VMs were created manually through Proxmox, then provisioned with Ansible. Jobs
were run in containers orchestrated through Nomad. Access to applications was
proxied through Traefik, using the Consul integration to discover which services
should be exposed.

Every workload moved from Nomad to Kubernetes, and the Nomad, Consul and Vault
servers were decommissioned in December 2026 (#28,
[ADR 0004](../decisions/0004-retire-nomad-before-green-cluster.md)).
