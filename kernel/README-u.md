# susfs-kernel-u — realme GT (RMX2202) AndroidU 5.4.254 自编译内核

## 现状(2026-12-01)

| 项 | 状态 |
|---|---|
| 源码树 | `realme_gt2-realme_gt-AndroidU-kernel-source` (SUBLEVEL=254, a66849e) |
| vendor 树 | `realme_gt2_realme_gt-AndroidU-vendor-source` (真 techpack + vendor/oplus/kernel) |
| 设备 | RMX2202_14.0.0.1700(CN01), 运行 `5.4.254-qgki-ga66849e0710c-dirty` |
| **设备状态** | **KernelSU-Next v3.4.2 (uapi 5) 内置驱动 + SUSFS v1.5.5**，当前内核 **#29** |
| 当前 boot | `boot-shellsu-adbonly.img` md5=`849d2396`（= 设备 boot_b 实测值） |
| 工具链 | **Clang 11 + LTO + CFI**(与设备一致,见下) |
| 构建状态 | KSU+SUSFS 集成 Image 编译成功 + CRC_GATE=PASS,已解决 bootloop / UAPI / manager / allow_shell 四个问题 |

### 内核迭代里程碑

| # | boot 镜像 | md5 | 内容 |
|---|---|---|---|
| — | `boot-vanilla-test.img` | ea52ff18 | 纯原厂内核（无 KSU/SUSFS），验证构建链 |
| — | `boot_b_preflash-magisk31.img` | 0672163c | Magisk 31 原始状态（完全回滚点） |
| #26 | `boot-ksu-final.img` | be845b20 | 首个可用 KSU（execve ABI 修复后） |
| #27 | `boot-manager-uapi5.img` | dd6fb01b | UAPI 6→5 + track_throne 补丁，manager 可用 |
| #29 | `boot-shellsu-adbonly.img` | 849d2396 | shell_su_adb_only 默认开启（**当前**） |

> 完整问题分析见 `notes-u.md` 对应章节（UAPI 不匹配、manager crowning、allow_shell 暴露面）。

### bootloop 根因(2026-11-30 定位并修复)

`fs/exec.c` 用旧版 KSU 的 **5 参数签名**声明并调用了 `ksu_handle_execve_sucompat`,
而 KernelSU-Next v3.4.2 的实现是 **3 参数**。C 链接不做类型检查,参数整体错位后
`regs` 变成 `NULL`,`PT_REGS_PARM2(regs)` 直接空指针解引用。`execve` 是 init(PID 1)
的第一个关键 syscall,`ksu_su_compat_enabled` 默认 `true` 且无开关保护
→ 内核在能写任何日志之前就 panic(所以 pstore 里什么都没有)。

修复:移除 `fs/exec.c` 里 `SYSCALL_DEFINE3(execve)` 和 `COMPAT_SYSCALL_DEFINE3(execve)`
的 hook。KSUN 已通过 syscall dispatcher 的 `ksu_hook_execve` + sys_enter tracepoint
处理 execve,这处 in-tree hook 本就冗余。

二分依据:vanilla(无 KSU/SUSFS)✅ 启动,62 stock 模块加载;KSU-only(14 个 SUSFS 全关)
❌ 同样挂死 → 元凶是 KSU 驱动本身,与 SUSFS 挂载 hook 无关。
详见 `notes-u.md` 末尾章节。

## 为什么必须 Clang + LTO + CFI

1. 设备 stock 模块带 CFI 插桩(`<fn>.cfi_jt`,依赖 `__cfi_slowpath`)
2. `struct module` 在 `CONFIG_CFI_CLANG` 下多出字段 → GCC 构建的
   `__crc_module_layout = 0x3e36746b` ≠ stock 要求 `0xdc7fd1bf`
   → 所有 stock 模块在 check_version 第一关被拒 → bootloop
3. 设备 config 明确:LTO_CLANG=y / CFI_CLANG=y / CFI_CLANG_SHADOW=y /
   SHADOW_CALL_STACK=y / INIT_STACK_ALL_ZERO=y

## 关键脚本

| 脚本 | 作用 |
|---|---|
| `crc_gate.py` | **刷机前门禁**:对比 Module.symvers 与 stock 模块需求 CRC |
| `stock_required.py` | 解析 stock .ko 的 `__versions`/`__ksymtab_*`,生成需求表 |
| `build_clang.sh` | Clang+LTO+CFI vanilla Image 构建 |
| `integrate_u.sh` | susfs+KSUN 集成(含 U 树两处手工 hunk) |
| `build_integrated_clang.sh` | 集成后构建 Image + modules |
| `repack_boot.sh` | 设备端重打包 boot(新 Image + stock ramdisk + 原 dtb) |
| `fix_dangling.py` | 修复 GPL 树悬空符号链 |

## 门禁流程(不可跳过)

```bash
# 1. vanilla 构建后
make ... modules                       # 生成 Module.symvers
python3 stock_required.py stock-modules/all --flat
python3 crc_gate.py kernel-src/Module.symvers
# 必须 CRC_GATE=PASS 才能继续

# 2. 集成 KSU+SUSFS 后重跑同一门禁
```

`stock-modules/all` 顶层 99 个 .ko 才是门禁对象(vermagic 带 `-qgki-`,
module_layout=0xdc7fd1bf);`5.4-gki/` 下 279 个属于另一种构建,设备不加载。

## 构建环境

```bash
docker build -f Dockerfile.clang11 -t mzk-kbuild-c11 .
docker run -d --name mzk-clangX -v "$PWD":/work -w /work mzk-kbuild-c11 bash /work/build_clang.sh
```

镜像要点:clang-11/lld-11/llvm-11 + **无后缀工具软链**(`llvm-nm` 等,
5.4 LTO 构建硬编码调用,缺了会导致 `.symversions` 全不生成、CRC 静默丢失)。

## 已知风险

- 源码树 2024-07(RMX3310_14.0.0.800),设备内核 2025-02(d4cf24744491,未公开)
  → 跨 7 个月安全补丁,部分符号 CRC 可能仍不同,由门禁量化
- LTO 全量链接:单进程 ~96% CPU / 3.4GB RSS / 1.2GB+ 缓存,耗时显著

## 详细记录

见 `notes-u.md`(逐轮构建记录、stock 模块全集分析、关键转向证据链)。
