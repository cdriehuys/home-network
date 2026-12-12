# The throwaway proof instance (#48): TF_WORKSPACE=proof just metal.
# It runs next to production, so every name and IP here must differ from it.

vm_name_prefix = "proof"

# proof-server and proof-agent-1 on .9 and .10. Check that both are free and
# outside the DHCP range before applying.
first_ip    = 9
agent_count = 1

vm_template = "debian-13.8.0-amd64-netinst-2026-12-12T18-27-23"

server_memory = 2048
agent_memory  = 4096

# The Z-Wave stick stays with production.
zwave_vm = ""
