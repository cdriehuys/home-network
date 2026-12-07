#!/usr/bin/env python3
"""Compare the generated TrueNAS disk snapshot with the hand-kept drive inventory.

Reports anything out of sync and exits 1 if a problem is found. Columns are
looked up by header name, so the CSV's columns can change freely as long as
Serial, Host and Status exist.

Usage: scripts/check-drive-inventory.py [snapshot.md] [drives.csv]
"""

import csv
import sys
from pathlib import Path

HOST = "freenas"
WORKING = {"In Use", "Suspect"}
STATUSES = WORKING | {"Storage"}


def attached_serials(snapshot: Path) -> list[str]:
    """Serials from the first column of the snapshot's Markdown table."""
    serials = []
    for line in snapshot.read_text().splitlines():
        if not line.startswith("| "):
            continue
        first = line.split("|")[1].strip()
        if first and first != "Serial" and not first.startswith("---"):
            serials.append(first)
    return serials


def main() -> int:
    snapshot = Path(sys.argv[1] if len(sys.argv) > 1 else "docs/inventory/truenas-disks.md")
    inventory = Path(sys.argv[2] if len(sys.argv) > 2 else "docs/inventory/drives.csv")

    with inventory.open(newline="") as f:
        rows = {row["Serial"].strip(): row for row in csv.DictReader(f)}
    attached = attached_serials(snapshot)

    problems = []
    for serial, row in rows.items():
        if row["Status"] not in STATUSES:
            problems.append(
                f"{serial} has status '{row['Status']}'. Use one of {sorted(STATUSES)}; "
                "dead or returned drives are removed (see docs/inventory/README.md)."
            )
    for serial in attached:
        row = rows.get(serial)
        if row is None:
            problems.append(f"{serial} is attached but missing from the inventory. Add a row.")
        elif row["Status"] not in WORKING:
            problems.append(f"{serial} is attached but its status is '{row['Status']}'. Expected one of {sorted(WORKING)}.")
        elif row["Host"] != HOST:
            problems.append(f"{serial} is attached to {HOST} but its host is '{row['Host']}'.")
    for serial, row in rows.items():
        if row["Host"] == HOST and row["Status"] in WORKING and serial not in attached:
            problems.append(
                f"{serial} is listed as '{row['Status']}' on {HOST} but isn't attached. "
                "Clear its host, or remove the row if it's dead or returned."
            )

    print(f"Checking {snapshot} against {inventory}")
    if not problems:
        print("  Inventory matches the snapshot.")
        return 0
    for p in problems:
        print(f"  - {p}")
    print(f"{len(problems)} problem(s). Fix drives.csv, then commit both files with the reason.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
