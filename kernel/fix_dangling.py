#!/usr/bin/env python3
"""修复 AndroidU GPL 树的悬空符号链:重定向到 vendor-src 真实内容,或 stub 兜底

GPL 发布的 kernel 树原始布局是 project/kernel/msm-5.4/... + project/vendor/...,
相对链接按 6 层 ../ 计算;我们把它放在 project/kernel-src 下,层级少了 2,
所以全部链接失效。这里统一改为指向 vendor-src 下的等价路径。
"""
import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
KS = os.path.join(ROOT, "kernel-src")
VS = os.path.join(ROOT, "vendor-src")

fixed, stubbed, kept = [], [], []

for dirpath, dirnames, filenames in os.walk(KS):
    for name in list(dirnames) + list(filenames):
        if name == "vendor" and os.path.join(dirpath, name) == os.path.join(KS, "vendor"):
            continue  # 我们手工建的 vendor -> vendor-src/vendor
        p = os.path.join(dirpath, name)
        if not os.path.islink(p) or os.path.exists(p):
            continue
        t = os.readlink(p)
        parts = [x for x in t.split("/") if x not in ("..", ".", "")]
        norm = "/".join(parts)

        candidates = [
            os.path.join(VS, norm),                                   # vendor/... 或 kernel/msm-5.4/...
            os.path.normpath(os.path.join(dirpath, t)),               # 原地解析
            os.path.join(KS, norm),                                   # 根下解析
            os.path.join(VS, "kernel/msm-5.4", norm),                 # techpack 等
        ]
        # 特殊:arch/arm64/boot/dts/vendor -> vendor/qcom/proprietary/devicetree
        if norm.endswith("devicetree") and not os.path.exists(candidates[0]):
            alt = os.path.join(VS, "vendor/qcom/proprietary/devicetree")
            if os.path.exists(alt):
                candidates.insert(0, alt)

        target = None
        for c in candidates:
            if os.path.exists(c):
                target = c
                break

        os.remove(p)
        if target:
            rel = os.path.relpath(target, dirpath)
            os.symlink(rel, p)
            fixed.append((p, rel))
        else:
            if name.endswith((".h", ".c")):
                with open(p, "w") as f:
                    f.write("/* stub: source not published in GPL release */\n")
                stubbed.append(p)
            else:
                os.makedirs(p, exist_ok=True)
                with open(os.path.join(p, "Kconfig"), "w") as f:
                    f.write("# stub: source not published\n")
                with open(os.path.join(p, "Makefile"), "w") as f:
                    f.write("")
                stubbed.append(p)

print(f"fixed={len(fixed)} stubbed={len(stubbed)}")
for p, r in fixed[:10]:
    print(f"  FIX  {os.path.relpath(p, KS)} -> {r}")
for p in stubbed[:10]:
    print(f"  STUB {os.path.relpath(p, KS)}")

remain = []
for dirpath, dirnames, filenames in os.walk(KS):
    for name in dirnames + filenames:
        p = os.path.join(dirpath, name)
        if os.path.islink(p) and not os.path.exists(p):
            remain.append(p)
print(f"残余断链: {len(remain)}")
for p in remain[:10]:
    print("  LEFT", os.path.relpath(p, KS), "->", os.readlink(p))
