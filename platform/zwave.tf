# The one deliberate node pin: zwave-js needs the Z-Wave stick, which Proxmox
# passes through to a single VM (`zwave_agent` in metal/). The node comes from
# metal's state, so the two can't disagree.
# See docs/systems/home-assistant.md#move-the-z-wave-stick-to-another-node.
locals {
  zwave_node = data.terraform_remote_state.metal.outputs.zwave_node
}

resource "kubernetes_labels" "zwave_node" {
  count = local.zwave_node == "" ? 0 : 1

  api_version = "v1"
  kind        = "Node"
  # Own field manager, so other kubernetes_labels on this node don't strip it.
  field_manager = "terraform-zwave"

  metadata {
    name = local.zwave_node
  }

  labels = {
    "home-network/zwave-stick" = "true"
  }
}

moved {
  from = kubernetes_labels.zwave_node
  to   = kubernetes_labels.zwave_node[0]
}
