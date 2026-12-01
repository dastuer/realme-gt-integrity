#!/usr/bin/env python3
"""CRC 预校验门禁:对比 stock 模块所需符号 CRC 与我们内核构建的 Module.symvers

原理:CONFIG_MODVERSIONS 下,模块加载时内核逐个比对模块 __versions 段里记录的
符号 CRC 与内核 kcrctab 中的值,不一致即拒载("disagrees about version of
symbol")。如果 stock vendor 模块需要的所有符号 CRC 都能在我们构建的
Module.symvers 中匹配,内核才可能正常引导。

用法:
  python3 crc_check.py <Module.symvers> <stock.ko> [...]
"""
import struct
import sys
import glob


def parse_module_versions(path, e="<"):
    """解析 ELF64 arm64 模块的 __versions 段 -> {symbol: crc}"""
    d = open(path, "rb").read()
    if d[:4] != b"\x7fELF" or d[4] != 2:
        raise SystemExit(f"{path}: not ELF64")
    le = d[5] == 1
    e = "<" if le else ">"
    (shoff,) = struct.unpack_from(e + "Q", d, 0x28)
    (shentsize,) = struct.unpack_from(e + "H", d, 0x3A)
    (shnum,) = struct.unpack_from(e + "H", d, 0x3C)
    (shstrndx,) = struct.unpack_from(e + "H", d, 0x3E)

    def sh(i):
        off = shoff + i * shentsize
        return struct.unpack_from(e + "IIQQQQIIQQ", d, off)

    strtab_sh = sh(shstrndx)
    strtab = d[strtab_sh[4]:strtab_sh[4] + strtab_sh[5]]

    vers_sh = None
    for i in range(shnum):
        s = sh(i)
        name = strtab[s[0]:].split(b"\0")[0].decode(errors="replace")
        if name == "__versions":
            vers_sh = s
            break
    if not vers_sh:
        return {}

    off, size = vers_sh[4], vers_sh[5]
    # struct modversion_info { unsigned long crc; char name[56]; } => 64B on arm64
    rec = 8 + 56
    assert size % rec == 0, (path, size, rec)
    out = {}
    for i in range(size // rec):
        base = off + i * rec
        (crc,) = struct.unpack_from(e + "Q", d, base)
        nm = d[base + 8:base + 8 + 56].split(b"\0")[0].decode(errors="replace")
        if nm:
            out[nm] = crc
    return out


def parse_symvers(path):
    """Module.symvers 行:0xCRC\\tsymbol\\tmodule\\tEXPORT_SYMBOL"""
    out = {}
    for line in open(path, errors="replace"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) < 2:
            continue
        try:
            crc = int(parts[0], 16)
        except ValueError:
            continue
        out[parts[1]] = crc
    return out


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    symvers_path = sys.argv[1]
    mods = sys.argv[2:] or glob.glob("stock-modules/*.ko")
    symvers = parse_symvers(symvers_path)
    print(f"Module.symvers: {symvers_path} ({len(symvers)} symbols)")

    total_ok = total_bad = total_missing = 0
    worst = []
    for m in mods:
        need = parse_module_versions(m)
        if not need:
            print(f"\n{m}: no __versions (非 modversions 模块?)")
            continue
        ok = bad = missing = 0
        bad_list = []
        for sym, crc in need.items():
            if sym in symvers:
                if symvers[sym] == crc:
                    ok += 1
                else:
                    bad += 1
                    bad_list.append((sym, hex(symvers[sym]), hex(crc)))
            else:
                missing += 1
                bad_list.append((sym, "MISSING", hex(crc)))
        total_ok += ok
        total_bad += bad
        total_missing += missing
        print(f"\n{m}: {len(need)} symbols | OK={ok} BAD={bad} MISSING={missing}")
        for sym, got, want in bad_list[:10]:
            print(f"   {sym}: ours={got} stock={want}")
        worst.append((bad + missing, m))

    print("\n=== 汇总 ===")
    print(f"OK={total_ok} BAD={total_bad} MISSING={total_missing}")
    verdict = "PASS" if (total_bad == 0 and total_missing == 0) else "FAIL"
    print(f"CRC_GATE={verdict}")
    sys.exit(0 if verdict == "PASS" else 1)


if __name__ == "__main__":
    main()
