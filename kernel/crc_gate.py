#!/usr/bin/env python3
"""最终 CRC 门禁:用 kernel-src/Module.symvers 对比设备 stock 模块的符号需求

数据来源:
  stock_required.json  = 顶层 99 个 stock .ko 的 __versions 并集(符号 -> CRC)
                         由 stock_required.py 生成(仅 --flat,不含 5.4-gki/)
  stock_exported.json  = 这些 stock .ko 自身导出的符号(__ksymtab_*)
  Module.symvers       = 我们内核编译产物(vmlinux + 树内模块)

判定:
  OK      我们的 CRC 与 stock 需求一致
  BAD     我们导出该符号但 CRC 不同 -> 模块拒载,必须修(配置/源码差异)
  MODULE  我们没导出,但由设备上另一个 stock .ko 提供 -> 可接受(它不换)
  MISSING 谁都没有 -> 我们的内核缺功能 -> 必须修

退出码 0 = PASS(BAD=0 且 MISSING=0)
"""
import json
import sys


def parse_symvers(path):
    out = {}
    for line in open(path, errors="replace"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) < 2:
            continue
        try:
            out[parts[1]] = int(parts[0], 16)
        except ValueError:
            continue
    return out


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: crc_gate.py <Module.symvers> [required.json] [exported.json]")
    symvers = parse_symvers(sys.argv[1])
    req_path = sys.argv[2] if len(sys.argv) > 2 else "stock_required.json"
    exp_path = sys.argv[3] if len(sys.argv) > 3 else "stock_exported.json"
    required = {k: int(v) for k, v in json.load(open(req_path)).items()}
    exported = set(json.load(open(exp_path)))

    ok = bad = module = missing = 0
    bad_list, missing_list = [], []
    for sym, crc in sorted(required.items()):
        if sym in symvers:
            if symvers[sym] == crc:
                ok += 1
            else:
                bad += 1
                bad_list.append((sym, hex(symvers[sym]), hex(crc)))
        elif sym in exported:
            module += 1
        else:
            missing += 1
            missing_list.append((sym, hex(crc)))

    print(f"Module.symvers symbols: {len(symvers)}")
    print(f"stock required symbols: {len(required)}")
    print(f"  OK      = {ok}  (内核 CRC 一致)")
    print(f"  MODULE  = {module}  (由 stock 模块自身提供)")
    print(f"  BAD     = {bad}  (CRC 不一致)")
    print(f"  MISSING = {missing}  (内核缺符号)")
    if bad_list:
        print("\n--- BAD (前 30) ---")
        for s, got, want in bad_list[:30]:
            print(f"  {s}: ours={got} stock={want}")
    if missing_list:
        print("\n--- MISSING (前 30) ---")
        for s, want in missing_list[:30]:
            print(f"  {s} (stock 需要 {want})")
    verdict = "PASS" if (bad == 0 and missing == 0) else "FAIL"
    print(f"\nCRC_GATE={verdict}")
    sys.exit(0 if verdict == "PASS" else 1)


if __name__ == "__main__":
    main()
