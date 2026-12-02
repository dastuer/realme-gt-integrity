#!/usr/bin/env python3
"""Apply one bisect variant of the Docker kernel config.

Background: enabling CONFIG_CGROUP_PIDS + CONFIG_CGROUP_DEVICE together made
ColorOS's init mount extra cgroup v1 controllers, after which Zygote's
createProcessGroup() returned EACCES and every app aborted at launch. This
script isolates which option is responsible, and lets us keep the smaller set
(if any) that leaves Android's cgroup management intact.

Variants (all include POSIX_MQUEUE/IPC_NS/PID_NS/DEVTMPFS):
  A = namespaces only            (no cgroup controllers)
  B = A + CGROUP_DEVICE
  C = A + CGROUP_PIDS
  D = A + CGROUP_DEVICE + CGROUP_PIDS   (= original minimal set)

Unselected controller symbols are explicitly written as "not set", so state
cannot leak between builds. Idempotent. Run with -I (reads no local modules).
"""
import re
import sys
from pathlib import Path

KERNEL = Path("/Users/huah/Desktop/WorkSpace/realme-gtneo-integrity/susfs-kernel-u/kernel-src/.config")

BASE = ["POSIX_MQUEUE", "IPC_NS", "PID_NS", "DEVTMPFS"]
CONTROLLERS = ["CGROUP_DEVICE", "CGROUP_PIDS"]

VARIANTS = {
    "A": [],
    "B": ["CGROUP_DEVICE"],
    "C": ["CGROUP_PIDS"],
    "D": ["CGROUP_DEVICE", "CGROUP_PIDS"],
}

# ABI-critical configs that must remain =y (drift detector, same as apply_docker_config.py)
ABI_CRITICAL = [
    "LTO", "LTO_CLANG", "CFI_CLANG", "CFI_CLANG_SHADOW",
    "SHADOW_CALL_STACK", "INIT_STACK_ALL_ZERO", "MODVERSIONS",
    "SMP", "PREEMPT", "MODULE_UNLOAD",
]


def state(lines, sym):
    for i, ln in enumerate(lines):
        if re.match(rf"^CONFIG_{sym}=", ln):
            return i, ln.split("=", 1)[1].strip()
        if re.match(rf"^# CONFIG_{sym} is not set", ln):
            return i, "n"
    return None, None


def set_sym(lines, sym, value):
    """Set a bool symbol to y/n, inserting after CONFIG_NET_NS when absent."""
    i, v = state(lines, sym)
    if v == value:
        return False
    if i is not None:
        lines[i] = f"CONFIG_{sym}=y\n" if value == "y" else f"# CONFIG_{sym} is not set\n"
        return True
    # absent from .config: insert near the namespaces block
    anchor = len(lines) - 1
    for j, ln in enumerate(lines):
        if ln.startswith("CONFIG_NET_NS="):
            anchor = j
            break
    lines.insert(anchor + 1, f"CONFIG_{sym}=y\n" if value == "y" else f"# CONFIG_{sym} is not set\n")
    return True


def main():
    if len(sys.argv) != 2 or sys.argv[1].upper() not in VARIANTS:
        print("usage: apply_test_config.py {A|B|C|D}")
        sys.exit(2)
    name = sys.argv[1].upper()

    lines = KERNEL.read_text().splitlines(keepends=True)

    for sym in ABI_CRITICAL:
        _, v = state(lines, sym)
        if v != "y":
            print(f"ABORT: ABI-critical {sym}={v} (expected y). Restore baseline first.")
            sys.exit(1)

    want_on = BASE + VARIANTS[name]
    changed = []
    for sym in BASE + CONTROLLERS:
        if set_sym(lines, sym, "y" if sym in want_on else "n"):
            changed.append(f"{sym}={'y' if sym in want_on else 'n'}")

    KERNEL.write_text("".join(lines))

    lines = KERNEL.read_text().splitlines(keepends=True)
    print(f"VARIANT={name}")
    print(f"CHANGED: {', '.join(changed) if changed else 'none (already applied)'}")
    for sym in BASE + CONTROLLERS:
        _, v = state(lines, sym)
        print(f"  {sym:<16} {str(v):>4}")
    for sym in ABI_CRITICAL:
        _, v = state(lines, sym)
        if v != "y":
            print(f"ERROR: ABI drift: {sym}={v}")
            sys.exit(1)
    print("RESULT: OK")


if __name__ == "__main__":
    main()
