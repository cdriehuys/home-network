#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Pick a name and an IP block for a new cluster instance, and write its tfvars.

Each instance is named after a pet: one short lowercase word, used as its
OpenTofu workspace, its VM names (<pet>-server, <pet>-agent-N) and its own
domain (<pet>.lan.qidux.com). Instances take turns on two IP blocks. See
docs/decisions/0016-pet-named-instances-stable-apps-domain.md.

Run through `just new-instance`:

  just new-instance                 pick a free name and block, write the files
  just new-instance --name otter    use this name
  just new-instance --dry-run       print the files instead of writing them

It writes metal/<pet>.tfvars and platform/<pet>.tfvars, for an instance that
runs only homepage and doesn't hold the Z-Wave stick. The comments in them say
what to change for the instance that goes live.
"""

import argparse
import random
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
METAL = ROOT / "metal"
PLATFORM = ROOT / "platform"

# Short and easy to type. Nothing here should be a LAN host's name: the DNS
# entry for <pet>.lan.qidux.com would hide it.
NAMES = [
    "otter", "badger", "heron", "lynx", "marten", "newt", "ibis", "koala",
    "lemur", "moose", "okapi", "panda", "puffin", "quail", "raven", "robin",
    "seal", "sloth", "stoat", "tapir", "tern", "vole", "wren", "yak", "zebra",
    "bison", "crane", "dingo", "egret", "ferret", "gecko", "hare", "jackal",
    "kiwi", "llama", "mole", "orca", "owl", "pika", "skunk", "swift", "toad",
]

# Server at the first address, agents after it. Keep in step with first_ip's
# validation in metal/vars.tf and docs/systems/proxmox.md.
BLOCKS = {"A": 16, "B": 24}
BLOCK_SIZE = 8

# Stacks' own tfvars that aren't instances.
NOT_INSTANCES = {"local.auto"}

NAME_RE = re.compile(r"^[a-z]+$")


def instance_files(stack: Path) -> dict[str, Path]:
    return {
        p.name.removesuffix(".tfvars"): p
        for p in stack.glob("*.tfvars")
        if p.name.removesuffix(".tfvars") not in NOT_INSTANCES
    }


def used_blocks() -> dict[str, str]:
    """Block letter => the instance whose metal tfvars holds it."""
    used = {}
    for name, path in instance_files(METAL).items():
        m = re.search(r"^\s*first_ip\s*=\s*(\d+)", path.read_text(), re.MULTILINE)
        for letter, first in BLOCKS.items():
            if m and int(m.group(1)) == first:
                used[letter] = name
    return used


def workspaces() -> set[str] | None:
    """Workspaces in either stack's state, or None if they can't be listed."""
    names: set[str] = set()
    for stack in (METAL, PLATFORM):
        try:
            out = subprocess.run(
                ["tofu", f"-chdir={stack}", "workspace", "list"],
                capture_output=True, text=True, check=True, timeout=120,
            ).stdout
        except (OSError, subprocess.SubprocessError):
            return None
        names.update(line.strip(" *") for line in out.splitlines() if line.strip())
    return names


def default_vm_template() -> str:
    text = (METAL / "vars.tf").read_text()
    m = re.search(r'variable "vm_template" \{.*?default\s*=\s*"([^"]+)"', text, re.DOTALL)
    if not m:
        sys.exit("Couldn't find vm_template's default in metal/vars.tf.")
    return m.group(1)


def metal_tfvars(name: str, letter: str, agents: int) -> str:
    first = BLOCKS[letter]
    last = first + BLOCK_SIZE - 1
    return f"""\
# Instance {name}: TF_WORKSPACE={name} just metal. Written by just new-instance.
# See docs/systems/kubernetes.md#instances.

# IP block {letter}: {name}-server on .{first}, agents after it, up to .{last}.
first_ip    = {first}
agent_count = {agents}

vm_template = "{default_vm_template()}"

server_memory = 2048
agent_memory  = 4096

# The agent that gets the Z-Wave stick: 1 on the instance that goes live,
# moved over at the cutover (docs/systems/home-assistant.md). 0 for none.
zwave_agent = 0
"""


def platform_tfvars(name: str) -> str:
    return f"""\
# Instance {name}: TF_WORKSPACE={name} just platform. Written by just new-instance.
# Argo CD is at argocd.{name}.lan.qidux.com, apps at <app>.apps.lan.qidux.com.

# Production's issuer. Switch to "letsencrypt-staging" only while debugging
# failed issuance, then back.
cert_issuer = "letsencrypt-production"

# Only homepage, so nothing that acts on the outside world runs next to the
# live instance. For the instance that goes live: "*.yaml".
# TF_VAR_apps_revision=<branch> tests Applications that aren't merged yet.
apps_include = "{{homepage.yaml}}"

# No private apps, even when local.auto.tfvars sets them. Remove this line on
# the instance that goes live.
private_apps_repo = ""
"""


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--name", help="Instance name. Default: a random free one.")
    parser.add_argument("--agents", type=int, default=3, help="Number of agents (1-7). Default: 3.")
    parser.add_argument("--dry-run", action="store_true", help="Print the files instead of writing them.")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)

    if not 1 <= args.agents <= BLOCK_SIZE - 1:
        sys.exit(f"--agents must be 1-{BLOCK_SIZE - 1}: the server and agents share an {BLOCK_SIZE}-address block.")

    used = used_blocks()
    free = [letter for letter in BLOCKS if letter not in used]
    if not free:
        holders = ", ".join(f"{letter}: {name}" for letter, name in sorted(used.items()))
        sys.exit(f"Both IP blocks are taken ({holders}). Tear one instance down first.")
    letter = free[0]

    taken = set(instance_files(METAL)) | set(instance_files(PLATFORM))
    ws = workspaces()
    if ws is None:
        print("Warning: couldn't list workspaces (tofu init, .env?). Checked only the tfvars files.", file=sys.stderr)
    else:
        taken |= ws

    if args.name:
        name = args.name
        if not NAME_RE.match(name) or name == "default":
            sys.exit(f"{name!r}: use one lowercase word.")
        if name in taken:
            sys.exit(f"{name!r} is already used by an instance or a workspace.")
    else:
        choices = [n for n in NAMES if n not in taken]
        if not choices:
            sys.exit("Every built-in name is taken. Pass --name.")
        name = random.choice(choices)

    files = {
        METAL / f"{name}.tfvars": metal_tfvars(name, letter, args.agents),
        PLATFORM / f"{name}.tfvars": platform_tfvars(name),
    }

    for path, text in files.items():
        rel = path.relative_to(ROOT)
        if args.dry_run:
            print(f"===== {rel} =====\n{text}")
        else:
            path.write_text(text)
            print(f"Wrote {rel}")

    first = BLOCKS[letter]
    ips = "\n".join(f'      - "192.168.1.{first + i}"' for i in range(args.agents + 1))
    print(f"""
Instance {name}, IP block {letter} (.{first}-.{first + BLOCK_SIZE - 1}).

Before `TF_WORKSPACE={name} just metal`:
  * Check that the block is outside DHCP and free: no ping or ARP reply.
  * Check that no LAN host is called {name}:
    dig {name}.lan.qidux.com @ns1.lan.qidux.com returns nothing.
  * After `just metal`, add this to unbound_static_routes in
    provisioning/group_vars/dns/dns.yml and run provisioning/dns.yml:

  {name}:
    hostname: {name}.lan.qidux.com
    ips:
{ips}
""")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
