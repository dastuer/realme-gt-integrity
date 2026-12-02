#!/usr/bin/env python3
"""Safely toggle Docker-required kernel config bools in .config.

Idempotent: run multiple times is safe. Verifies ABI-critical configs (LTO/CFI)
are intact before and after. Two modes:
  apply   - enable the docker bools
  check   - only report current state, no writes
"""
import re
import shutil
import sys
from pathlib import Path

KERNEL = Path("/Users/huah/Desktop/WorkSpace/realme-gtneo-integrity/susfs-kernel-u/kernel-src/.config")
BACKUP = KERNEL.with_name(".config.docker-baseline")

# Symbols to enable (all bool, no deps that pull extra modules)
ENABLE = [
    "SYSVIPC", "POSIX_MQUEUE", "IPC_NS", "PID_NS", "USER_NS",
    "CGROUP_PIDS", "CGROUP_DEVICE", "DEVTMPFS",
    "BRIDGE_NETFILTER", "NETFILTER_XT_MATCH_ADDRTYPE",
]
# ABI-critical configs that must remain =y (drift detector)
ABI_CRITICAL = [
    "LTO", "LTO_CLANG", "CFI_CLANG", "CFI_CLANG_SHADOW",
    "SHADOW_CALL_STACK", "INIT_STACK_ALL_ZERO", "MODVERSIONS",
    "SMP", "PREEMPT", "MODULE_UNLOAD",
]


def load(path):
    return path.read_text().splitlines(keepends=True)


def state(lines, sym):
    for i, ln in enumerate(lines):
        if re.match(rf"^CONFIG_{sym}=", ln):
            return i, ln.split("=", 1)[1].strip()
        if re.match(rf"^# CONFIG_{sym} is not set", ln):
            return i, "n"
    return None, None


def report(lines, label):
    print(f"--- {label} ---")
    for sym in ENABLE:
        i, v = state(lines, sym)
        print(f"  {sym:<32} {str(v):>4}  (line {i + 1 if i is not None else 'absent'})")
    print("  ABI-critical:")
    for sym in ABI_CRITICAL:
        i, v = state(lines, sym)
        flag = "OK" if v == "y" else "!!! DRIFT !!!"
        print(f"    {sym:<28} {str(v):>4}  {flag}")


def apply():
    lines = load(KERNEL)
    report(lines, "BEFORE")

    # Drift guard: refuse if ABI-critical configs already broken
    for sym in ABI_CRITICAL:
        _, v = state(lines, sym)
        if v != "y":
            print(f"ABORT: ABI-critical {sym}={v} (expected y). Restore baseline first.")
            sys.exit(1)

    if not BACKUP.exists():
        shutil.copy2(KERNEL, BACKUP)
        print(f"Backup created: {BACKUP}")
    else:
        print(f"Backup already exists: {BACKUP} (left untouched)")

    changed = []
    for sym in ENABLE:
        i, v = state(lines, sym)
        if v == "y":
            continue
        if i is not None and v == "n":
            lines[i] = f"CONFIG_{sym}=y\n"
            changed.append(sym)
        elif i is None:
            # IPC_NS may be absent entirely (Kconfig unreachable) -> insert a line
            # Insert after NET_NS line if found, else append at end of namespaces block.
            anchor = None
            for j, ln in enumerate(lines):
                if ln.startswith("CONFIG_NET_NS="):
                    anchor = j
                    break
            if anchor is None:
                anchor = len(lines) - 1
            lines.insert(anchor + 1, f"CONFIG_{sym}=y\n")
            changed.append(sym + "(inserted)")

    KERNEL.write_text("".join(lines))
    print(f"\nWrote {KERNEL}")
    print(f"Changed ({len(changed)}): {', '.join(changed) if changed else 'none (already applied)'}")

    lines2 = load(KERNEL)
    report(lines2, "AFTER")
    # Post-check
    for sym in ENABLE:
        _, v = state(lines2, sym)
        if v != "y":
            print(f"ERROR: {sym} still {v} after apply")
            sys.exit(1)
    for sym in ABI_CRITICAL:
        _, v = state(lines2, sym)
        if v != "y":
            print(f"ERROR: ABI drift introduced: {sym}={v}")
            sys.exit(1)
    print("\nRESULT: OK — all docker bools enabled, ABI-critical configs intact")


def main():
    global KERNEL, BACKUP
    args = sys.argv[1:]
    mode = args[0] if args else "check"
    # optional: --file <path> to target a different config (e.g. config_device_clang)
    if "--file" in args:
        idx = args.index("--file")
        if idx + 1 >= len(args):
            print("--file requires a path")
            sys.exit(2)
        KERNEL = Path(args[idx + 1])
        BACKUP = KERNEL.with_name(KERNEL.name + ".docker-baseline")
    if mode == "apply":
        apply()
    elif mode == "check":
        report(load(KERNEL), f"CHECK ({KERNEL.name})")
    else:
        print("usage: apply_docker_config.py [apply|check] [--file <path>]")
        sys.exit(2)


if __name__ == "__main__":
    main()
