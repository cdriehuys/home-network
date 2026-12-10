# The one deliberate node pin: zwave-js needs the Z-Wave stick, which Proxmox
# passes through to a single VM (`zwave_vm` in metal/). Keep the two in step.
# See docs/systems/home-assistant.md#move-the-z-wave-stick-to-another-node.
variable "zwave_node" {
  type        = string
  description = "Node that has the Z-Wave stick, or \"\" for none. Must match zwave_vm in metal/."
  default     = "k8s-agent-1"
}

resource "kubernetes_labels" "zwave_node" {
  count = var.zwave_node == "" ? 0 : 1

  api_version = "v1"
  kind        = "Node"
  # Own field manager, so other kubernetes_labels on this node don't strip it.
  field_manager = "terraform-zwave"

  metadata {
    name = var.zwave_node
  }

  labels = {
    "home-network/zwave-stick" = "true"
  }
}

moved {
  from = kubernetes_labels.zwave_node
  to   = kubernetes_labels.zwave_node[0]
}
