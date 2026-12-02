#!/usr/bin/env python3
"""Add a TEST-ONLY module CRC bypass to kernel/module.c.

Stock vendor .ko were built with namespace/cgroup options disabled; enabling
them shifts genksyms CRCs (~1000 symbols). This bypass lets them still load so
we can fastboot-boot test whether the layout change is tolerated in practice.

The patch is idempotent and keeps a .orig backup. REVERT before any permanent
flash: restore kernel/module.c.orig and rebuild with the baseline config.
"""
from pathlib import Path
import shutil
import sys

MODC = Path("/Users/huah/Desktop/WorkSpace/realme-gtneo-integrity/susfs-kernel-u/kernel-src/kernel/module.c")
BACKUP = MODC.with_suffix(".c.orig")
MARK = "DOCKER-ABI-BYPASS"
ANCHOR = """\t/* Exporting module didn't supply crcs?  OK, we're already tainted. */
\tif (!crc)
\t\treturn 1;
"""

PATCH = ANCHOR + """
\t/* TEST-ONLY: skip modversion CRC checks. Stock vendor modules were
\t * compiled with namespace/cgroup options disabled; enabling them shifts
\t * genksyms CRCs. Bypass lets them load for a fastboot-boot stability test.
\t * REVERT THIS PATCH before any permanent flash. */
\tpr_warn_once("DOCKER-ABI-BYPASS: skipping module version checks\\n");
\treturn 1;
"""


def main():
    text = MODC.read_text()
    if MARK in text:
        print("PATCH_ALREADY_APPLIED")
        return
    if ANCHOR not in text:
        print("ERROR: anchor not found in kernel/module.c; abort")
        sys.exit(1)
    if not BACKUP.exists():
        shutil.copy2(MODC, BACKUP)
        print(f"Backup created: {BACKUP}")
    MODC.write_text(text.replace(ANCHOR, PATCH, 1))
    print(f"PATCHED: {MODC}")
    # verify
    out = MODC.read_text()
    assert MARK in out and out.count(MARK) == 1
    print("VERIFY: bypass marker present exactly once")
    print("REVERT: cp kernel/module.c.orig kernel/module.c")


if __name__ == "__main__":
    main()
