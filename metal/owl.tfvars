# Instance owl: TF_WORKSPACE=owl just metal. Written by just new-instance.
# See docs/systems/kubernetes.md#instances.

# IP block A: owl-server on .16, agents after it, up to .23.
first_ip    = 16
agent_count = 2

vm_template = "debian-13.8.0-amd64-netinst-2026-12-12T18-27-23"

server_memory = 2048
agent_memory  = 4096

# The agent that gets the Z-Wave stick: 1 on the instance that goes live,
# moved over at the cutover (docs/systems/home-assistant.md). 0 for none.
zwave_agent = 0
