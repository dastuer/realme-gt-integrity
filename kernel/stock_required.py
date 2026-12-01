#!/usr/bin/env python3
"""汇总设备 stock 模块的符号需求与导出符号

输出两份缓存(供 crc_check2.py 使用):
  stock_required.json  {symbol: crc}     = 所有 stock .ko __versions 的并集
  stock_exported.json  [symbol, ...]     = 所有 stock .ko __ksymtab_* 导出名

另做一致性检查:同一符号在不同模块里 CRC 不同 → 固件本身混了多份构建,
直接报出来。
"""
import json
import os
import struct
import sys


def parse_versions(path):
    d = open(path, "rb").read()
    if d[:4] != b"\x7fELF" or d[4] != 2:
        return {}
    e = "<" if d[5] == 1 else ">"
    (shoff,) = struct.unpack_from(e + "Q", d, 0x28)
    (shentsize,) = struct.unpack_from(e + "H", d, 0x3A)
    (shnum,) = struct.unpack_from(e + "H", d, 0x3C)
    (shstrndx,) = struct.unpack_from(e + "H", d, 0x3E)

    def sh(i):
        return struct.unpack_from(e + "IIQQQQIIQQ", d, shoff + i * shentsize)

    strtab_sh = sh(shstrndx)
    strtab = d[strtab_sh[4]:strtab_sh[4] + strtab_sh[5]]
    sections = {}
    for i in range(shnum):
        s = sh(i)
        nm = strtab[s[0]:].split(b"\0")[0].decode(errors="replace")
        sections[nm] = s
    out = {}
    if "__versions" in sections:
        s = sections["__versions"]
        off, size = s[4], s[5]
        rec = 64  # struct modversion_info: u64 crc + char name[56]
        for i in range(size // rec):
            base = off + i * rec
            (crc,) = struct.unpack_from(e + "Q", d, base)
            nm = d[base + 8:base + 64].split(b"\0")[0].decode(errors="replace")
            if nm:
                out[nm] = crc
    # 导出符号:__ksymtab_* / __kstrtab_* 符号名(从 .symtab 取)
    exported = []
    if ".symtab" in sections:
        s = sections[".symtab"]
        entsz = s[9] or 24
        cnt = s[5] // entsz
        strsh = sections.get(".strtab")
        stab = d[strsh[4]:strsh[4] + strsh[5]] if strsh else b""
        for i in range(cnt):
            base = s[4] + i * entsz
            (st_name,) = struct.unpack_from(e + "I", d, base)
            nm = stab[st_name:].split(b"\0")[0].decode(errors="replace")
            if nm.startswith("__ksymtab_"):
                exported.append(nm[len("__ksymtab_"):])
    return out, exported


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flat = "--flat" in sys.argv
    root = args[0] if args else "stock-modules/all"
    vers = {}
    conflicts = {}
    exported = set()
    files = []
    if flat:
        files = [os.path.join(root, f) for f in os.listdir(root) if f.endswith(".ko")]
    else:
        for dp, dn, fn in os.walk(root):
            for f in fn:
                if f.endswith(".ko"):
                    files.append(os.path.join(dp, f))
    files.sort()
    for p in files:
        need, exp = parse_versions(p)
        exported.update(exp)
        for sym, crc in need.items():
            if sym in vers and vers[sym] != crc:
                conflicts.setdefault(sym, {vers[sym]}).add(crc)
                conflicts[sym].add(crc)
            vers[sym] = crc
    json.dump({k: v for k, v in vers.items()}, open("stock_required.json", "w"))
    json.dump(sorted(exported), open("stock_exported.json", "w"))
    print(f"modules={len(files)} required_syms={len(vers)} exported_syms={len(exported)}")
    if conflicts:
        print(f"!! CRC 冲突符号: {len(conflicts)}")
        for s, cs in list(conflicts.items())[:10]:
            print("  ", s, [hex(c) for c in cs])
    else:
        print("CRC 一致性: OK(所有模块对同一符号的 CRC 相同)")


if __name__ == "__main__":
    main()
