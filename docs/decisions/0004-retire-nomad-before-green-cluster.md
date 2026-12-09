# 0004: Retire Nomad before building the green cluster

**Date:** 2026-12-07

**Superseded by:** [ADR 0009](./0009-rebuildable-before-blue-green.md), for building the green cluster. Retiring Nomad first still stands.

## Context

The plan was to build a new k3s cluster next to the current one (blue/green),
cut over, then retire Nomad. The [Proxmox host](../systems/proxmox.md#capacity)
has 32 GB of RAM, with 30 GB already allocated, and it was using swap. A second
cluster needs about 14 GB more. Nomad's guests (two compute VMs and eight
LXCs) use 12 GB.

## Decision

* Move the Nomad workloads onto the **current** cluster, decommission Nomad,
  Consul and Vault, and only then build the green cluster.
* Nomad also runs jobs that aren't in this repo. They are moved off Nomad like
  the others, and their details stay out of this public repo.

## Consequences

* The Nomad issues no longer wait for the cutover. Building the green cluster
  waits for Nomad to be gone.
* Workloads that move from Nomad land on the current cluster and move again at
  the cutover. Home Assistant's data moves twice, and the Z-Wave stick has to
  be passed through to a green VM.
* Freeing 12 GB leaves enough room for the green cluster at today's size. It
  doesn't leave room to grow, and the workloads moved from Nomad also need
  room in the current cluster.
