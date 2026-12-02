# 方案 A 详细实现调研 — chroot Ubuntu + 重编内核开启 Docker

> **设备**：realme GT / RMX2202 / 骁龙 888 (SM8350, lahaina) / Android 14 ColorOS 14
> **现状**：bootloader 已解锁；KernelSU-Next v3.4.2 root；自编译 5.4.254 内核（KSU-Next + SUSFS 内置）；v2rayNG TUN 是网络基础设施
> **目标**：在设备上稳定运行 Ubuntu arm64，并在其中运行**完整 Docker daemon**（非 proot、非 OCI 兼容层、非 VM）
> **调研日期**：2026-12-02
> **结论**：可行。核心工作量在**重编内核（补容器配置项）**这一步；rootfs / chroot / Docker 都是成熟套路。本机已有完整的 Clang 11 + LTO + CFI 构建管线和 CRC 门禁，边际成本可控。

---

## 0. 结论摘要

| 环节 | 结论 | 难度 |
|---|---|---|
| 内核 | 当前内核**能 chroot 但不能跑 Docker**（缺 PID_NS / IPC_NS / device cgroup 等）。需补 ~10 个配置项重编，沿用现有管线 | ★★★ 主要风险点 |
| rootfs | 下载官方 `ubuntu-base-24.04-base-arm64.tar.gz`（~28MB）解压即可，比 debootstrap 简单可靠 | ★ |
| chroot | 标准 mount（/proc /sys /dev /dev/pts /dev/shm /run）+ DNS 手动写 resolv.conf | ★★ |
| cgroup | Android 14 是混合布局（v2 在 /sys/fs/cgroup，v1 在 /dev/*），必须进私有 mount namespace 后用**绑定挂载**伪装成 Docker 期望的 v1 布局 | ★★★ 易踩坑 |
| Docker | 不用 systemd，直接跑 `dockerd`；驱动选 `cgroupfs`；数据目录放 `/data/docker` 避开 FBE 加密路径 | ★★ |
| 网络 | **强烈建议 host 网络**（`--network host` + `iptables=false`），天然兼容 v2rayNG TUN；bridge 方案要手动修策略路由 | ★★ |
| 自启动 | KernelSU `service.sh` / `/data/adb/service.d/*.sh` 里 late_start 启动 | ★ |

**最小可行路径**：先按第 2 节补内核 → 第 3~4 节搭 chroot → 第 5 节跑 Docker（host 网络 + vfs/overlay2）→ 验证通过后做第 6 节网络与自启动优化。

---

## 1. 现状与差距分析

### 1.1 设备与内核现状（本地实测）

| 项 | 事实 | 来源 |
|---|---|---|
| 内核版本 | `5.4.254-qgki-ga66849e0710c-dirty` | `README-u.md:9` |
| 源码树 | `realme_gt2-realme_gt-AndroidU-kernel-source`，commit `a66849e`，SUBLEVEL=254 | `README-u.md:7` |
| 当前 root | KernelSU-Next v3.4.2（uapi 5，内置驱动，非 LKM）+ SUSFS v1.5.5 | `README-u.md:10` |
| 当前内核序号 | **#29**，boot `boot-shellsu-adbonly.img` md5=`849d2396`（= 设备 boot_b），Image md5=`8a62da54` | `README-u.md:11,23`, `notes-u.md:1396-1421` |
| 工具链 | Clang 11 + LTO_CLANG + CFI_CLANG(_SHADOW) + SHADOW_CALL_STACK + INIT_STACK_ALL_ZERO | `README-u.md:49-50` |
| 网络 | v2rayNG TUN（`utun7788` / 198.18.0.1/15，`ip rule 1000 fwmark 0x1 lookup 2024`），**不可 force-stop** | 根 README 第五节 |
| 构建容器 | `mzk-kbuild-c11`（`Dockerfile.clang11`），集成构建容器 `mzk-fixv5` | `README-u.md:82-83`, `notes-u.md:1253` |

### 1.2 内核配置缺口（逐项核对 `.config`）

配置文件：`susfs-kernel-u/kernel-src/.config`（源自设备 `/proc/config.gz`，见 `notes-u.md:14,102,116`）

**已具备 ✅**

| 配置项 | 位置 | 作用 |
|---|---|---|
| `CONFIG_CGROUPS=y` | :178 | cgroups 主干 |
| `CONFIG_MEMCG=y` / `MEMCG_KMEM` / `MEMCG_SWAP(_ENABLED)` | :180- | 内存控制器 |
| `CONFIG_BLK_CGROUP=y` / `CGROUP_WRITEBACK=y` | :184-185 | blkio 控制器 |
| `CONFIG_CGROUP_SCHED=y` / `CPUSETS=y` | :186,189 | CPU 调度 / cpuset |
| `CONFIG_CGROUP_FREEZER=y` / `CPUACCT=y` / `BPF=y` | :192,196,198 | 其他控制器 |
| `CONFIG_NAMESPACES=y` / `UTS_NS=y` / `NET_NS=y` | :201-205 | namespace 主干 |
| `CONFIG_KEYS=y` | — | runc 需要 |
| `CONFIG_SECCOMP=y` / `SECCOMP_FILTER=y` | :439,713 | seccomp |
| `CONFIG_OVERLAY_FS=y` | :6341 | overlay2 存储驱动 |
| `CONFIG_TMPFS=y` / `FUSE_FS=y` / `PROC_FS=y` / `SYSFS=y` | :6338,6379,6392,6393 | 基础文件系统 |
| `CONFIG_BRIDGE=y` / `VETH=y` / `TUN=y` / `DUMMY=y` | :1294,2041,2039,2027 | Docker 网络 |
| `CONFIG_NF_CONNTRACK=y` / `NF_NAT=y` / `IP_NF_NAT=y` / `IP_NF_FILTER=y` / `IP_NF_TARGET_MASQUERADE=y` | :1065,1093,1214 | iptables NAT / MASQUERADE |
| `CONFIG_NETFILTER_XT_MATCH_COMMENT=y` / `CONNTRACK=y` / `NETFILTER_XT_TARGET_MASQUERADE=y` | 多处 | iptables match/target |
| `CONFIG_IKCONFIG=y` / `IKCONFIG_PROC=y` | — | 暴露 `/proc/config.gz`，便于 `check-config.sh` 自检 |
| `CONFIG_ANDROID_PARANOID_NETWORK` | **未定义** | 好事，无需处理（若定义为 y 才会按 GID 限制 socket，破坏容器网络） |
| `CONFIG_XT_QTAGUID` | **未定义** | 好事，5.4 树已移除，无 qtaguid 空指针 reboot 风险 |

**缺失 ❌（runc `check-config.sh` 要求，均为编译期 bool/module，无法靠现成 .ko 补）**

| 配置项 | 位置 | 作用 | runc 判定 | 决策 |
|---|---|---|---|---|
| `CONFIG_PID_NS` | :204（not set） | 容器 PID 命名空间，runc 强依赖 | **Generally Necessary** | **必开** |
| `CONFIG_IPC_NS` | 未出现（受 `SYSVIPC`/`POSIX_MQUEUE` 门控） | IPC 隔离 | **Generally Necessary** | **必开** |
| `CONFIG_SYSVIPC` | :41（not set） | IPC_NS 前置条件之一 | 依赖 | **必开** |
| `CONFIG_CGROUP_DEVICE` | :195（not set） | 设备白名单，runc 强依赖 | **Generally Necessary** | **必开** |
| `CONFIG_CGROUP_PIDS` | :190（not set） | 进程数限制（`--pids-limit`） | Optional（强烈建议） | **必开** |
| `CONFIG_POSIX_MQUEUE` | :42（not set） | POSIX 消息队列，runc 列为 necessary | **Generally Necessary** | **必开** |
| `CONFIG_BLK_CGROUP` | 已是 y | — | Optional | 已具备 |
| `CONFIG_BRIDGE_NETFILTER` | not set | 桥接流量过 netfilter | **Generally Necessary** | **必开** |
| `CONFIG_NETFILTER_XT_MATCH_ADDRTYPE` | not set | iptables addrtype match | **Generally Necessary** | **必开** |
| `CONFIG_NETFILTER_XT_MATCH_IPVS` | 未出现 | iptables ipvs match（需 IPVS） | **Generally Necessary** | 见下方说明 |
| `CONFIG_USER_NS` | :203（not set） | rootless Docker / UID 映射 | Optional | 建议开（无副作用） |
| `CONFIG_DEVTMPFS` | :1633（not set） | `/dev` 动态节点 | 建议 | **必开** |
| `CONFIG_NF_TABLES` | :1100（not set） | nftables | 有 iptables 即可不要 | 可选，先不开以减小改动面 |
| `CONFIG_VIRTUALIZATION`/KVM | :651（not set） | 完整 VM 方案 | 不涉及 | 不开 |

**⚠️ 关于 `NETFILTER_XT_MATCH_IPVS` 与 `FAIR_GROUP_SCHED`/`CFS_BANDWIDTH`**

- `NETFILTER_XT_MATCH_IPVS` 依赖 `CONFIG_IP_VS`；对纯 Docker（不用 Kubernetes/IPVS 模式）实际非必需。若 Kconfig 中该 match 无依赖无法单独打开，可跳过——`check-config.sh` 会标红但不影响 `docker run`。
- `FAIR_GROUP_SCHED` 被 `CONFIG_CGROUP_SCHED=y` 默认打开，但**本机为 not set**，原因是设备用了高通 WALT 调度器（`CONFIG_SCHED_WALT=y`，`notes-u.md` 多处）；`CFS_BANDWIDTH` 又 `depends on FAIR_GROUP_SCHED && !SCHED_WALT`（`init/Kconfig:948-950`）。**这两个不要动**——改调度器会破坏 stock 模块的调度行为并可能 bootloop。`--cpus` CPU 限额改用 `cpu.cfs_quota_us` 在此调度器下可能不可用，退而用 `cpuset-cpus` 绑核。

**Kconfig 依赖（本地 `kernel-src/init/Kconfig` 实测）**

```
config SYSVIPC           init/Kconfig:311   bool
config IPC_NS            init/Kconfig:1135  bool  depends on (SYSVIPC || POSIX_MQUEUE)
config USER_NS           init/Kconfig:1143  bool  default n
config PID_NS            init/Kconfig:1157  bool  default y
config CGROUP_PIDS       init/Kconfig:994   bool
config CGROUP_DEVICE     init/Kconfig:1063  bool
config FAIR_GROUP_SCHED  init/Kconfig:943   depends on CGROUP_SCHED  default CGROUP_SCHED
config CFS_BANDWIDTH     init/Kconfig:948   depends on FAIR_GROUP_SCHED && !SCHED_WALT
config NF_TABLES         net/netfilter/Kconfig:454  tristate  select NETFILTER_NETLINK
config DEVTMPFS          drivers/base/Kconfig:28
```

> `IPC_NS` 在 `.config` 里**完全没有行**（不是 `# ... is not set`），因为 `SYSVIPC` 和 `POSIX_MQUEUE` 都关着时它在 Kconfig 里不可达。开 `SYSVIPC=y` 或 `POSIX_MQUEUE=y` 后才会出现。

**最小新增集合**（改 `.config`，一次性打开）：
```ini
CONFIG_SYSVIPC=y
CONFIG_POSIX_MQUEUE=y
CONFIG_IPC_NS=y
CONFIG_PID_NS=y
CONFIG_USER_NS=y
CONFIG_CGROUP_PIDS=y
CONFIG_CGROUP_DEVICE=y
CONFIG_DEVTMPFS=y
CONFIG_BRIDGE_NETFILTER=y
CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y
# CONFIG_NF_TABLES=y           # 可选，先不开
# CONFIG_NETFILTER_XT_MATCH_IPVS=y  # 需 IP_VS，非必需，可跳过
```

**权威自检工具**：`check-config.sh`（Docker 官方把它作为 `contrib/check-config.sh` 分发）
```bash
wget https://raw.githubusercontent.com/opencontainers/runc/main/script/check-config.sh
chmod +x check-config.sh
./check-config.sh /proc/config.gz   # 或指向 .config
```
目标：所有 "Generally Necessary" 项为 `OK`。

---

## 2. 内核重编实施方案

### 2.1 总原则：最小改动 + 守住 CFI/CRC

这台设备是 **qgki 非标准树**，stock 模块全部带 CFI 插桩。`README-u.md:43-50`、`notes-u.md:96-114` 记录过血泪教训：GCC 构建的 `__crc_module_layout = 0x3e36746b` ≠ stock 要求 `0xdc7fd1bf`，导致所有 vendor 模块在 `check_version` 第一关被拒 → bootloop。因此：

- **必须**沿用 Clang 11 + LTO_CLANG + CFI_CLANG(_SHADOW) + SHADOW_CALL_STACK + INIT_STACK_ALL_ZERO
- **必须**用完整变量集（`build_integrated_clang.sh` 的 `MAKE_VARS`），缺一个都可能触发 `olddefconfig` 静默关掉 LTO/CFI
- **必须**在 flash 前过 `crc_gate.py`，`CRC_GATE=PASS` 才继续
- **必须**先用 `fastboot boot <img>` 临时试跑，确认能启动、stock 模块全加载，再 flash

好消息：新增的这些都是**编译期 bool**，不改变任何已导出函数的签名，只要 LTO/CFI 设置不漂移，CRC 风险很低。

### 2.2 当前构建管线（已实测）

| 项 | 事实 | 来源 |
|---|---|---|
| 当前 boot | `boot-shellsu-adbonly.img` md5=`849d2396`（= 设备 boot_b），201,326,592 B | `README-u.md:11,23` |
| 当前 Image | 45,830,656 B（LTO/CFI 完好时）；vmlinux 576,757,552 B | `notes-u.md:1188,355-378` |
| 集成构建脚本 | `build_integrated_clang.sh`（Image + modules）— **当前在用** | `README-u.md:60`, `notes-u.md:1253` |
| vanilla 构建脚本 | `build_clang.sh` | `README-u.md:58` |
| 集成脚本 | `integrate_u.sh`（KSU-Next + SUSFS + U 树两处手工 hunk） | `README-u.md:59` |
| boot 重打包 | `make_boot.sh` / `repack_boot.sh`（设备端） | `README-u.md:61` |
| 构建容器 | `mzk-kbuild-c11` 镜像，`mzk-fixv5` 集成构建容器 | `README-u.md:82-83`, `notes-u.md:1252-1253` |

**`build_integrated_clang.sh` 的 MAKE_VARS（必须原样保留）**：
```bash
ARCH=arm64 CC=clang-11 LD=ld.lld-11 AR=llvm-ar-11 NM=llvm-nm-11
OBJCOPY=llvm-objcopy-11 OBJDUMP=llvm-objdump-11 STRIP=llvm-strip-11
LLVM_NM=llvm-nm-11 LLVM_AR=llvm-ar-11
CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu-
KSU_GIT_VERSION_VALID=1 KSU_GIT_VERSION=3746 KSU_GIT_TAG=v3.4.2
```
> `KSU_GIT_VERSION=3746` 是因为 manager 要求 `KSU_VERSION >= 33188`（3746 commits → 33746），不要改。

**门禁脚本**（`README-u.md:64-77`、`crc_gate.py`）：
```bash
make ... modules                              # 生成 Module.symvers
python3 stock_required.py stock-modules/all --flat
python3 crc_gate.py kernel-src/Module.symvers # 必须输出 CRC_GATE=PASS
```
- 门禁对象只有 `stock-modules/all` 顶层 **99 个** `.ko`（vermagic 带 `-qgki-`，`module_layout=0xdc7fd1bf`）；`5.4-gki/` 下 279 个设备不加载，无关（`README-u.md:76-77`）
- 通过标准：`BAD=0` 且 `MISSING=0`；关键符号 `__cfi_slowpath=0x2cd90edd` MISSING 即表示 CFI 被关
- 历史 PASS 输出：`2098 OK / 23 MODULE / 0 BAD / 0 MISSING`（`notes-u.md:367-376`）
- 集成 KSU+SUSFS 后需重跑同一门禁

### 2.3 配置快照关系与编辑目标

| 文件 | 性质 |
|---|---|
| `config_device_5.4.254` | 早期 GCC dump，`LTO_NONE=y`，不能用 |
| `config_device_fresh` | `/proc/config.gz` 原始 dump，Clang 11.0.2，LTO/CFI 全开 |
| `config_device_clang` | **工作基线** = fresh + 4 处本地适配 + clang olddefconfig（`notes-u.md:126-129`） |
| `build-vanilla-ok/config_vanilla_ok` | 与 `config_device_clang` 字节相同，已知可用 |
| `kernel-src/.config` | **实际编译读取的文件** = `config_device_clang` + KSU/SUSFS 配置块 + `PANIC_TIMEOUT=5` |

- `integrate_u.sh:158-181` 会 `cp config_device_clang .config` 再追加 KSU/SUSFS 块。
  **⚠️ 若重跑 `integrate_u.sh`，只改 `.config` 的新配置会被覆盖！** 必须同步改 `config_device_clang`（或改 `integrate_u.sh` 追加块）。
- 历史提到的 `config_integrated_backup` **当前磁盘上不存在**（已清理），实操时自己 `cp .config .config.docker-baseline`。

### 2.4 配置漂移事故与预防（`notes-u.md:1183-1198`）

**事故**：为强制重编 `init.o`，手工跑了不带 `KSU_GIT_VERSION` 的 `make` → 触发 `olddefconfig`，静默关闭 LTO/LTO_CLANG/CFI_CLANG/CFI_CLANG_SHADOW（变 `LTO_NONE=y`）。后果：
- Image 从 45,830,656 缩到 41,308,672
- `CRC_GATE` 从 PASS 变 FAIL，`__cfi_slowpath` MISSING
- `kernelsu_init` 地址漂移 0xffffffc01276a8a0 → 0xffffffc012315c40

**预防**：
1. 改 `.config` 前先 `cp .config .config.docker-baseline`
2. 任何 `make` 都走 `build_integrated_clang.sh`，不手工裸跑
3. 改完后 `grep` 核对 LTO/CFI 五个开关仍为 `y`，Image 大小 ~45.8 MB
4. 若意外漂移，从基线恢复

另一个坑（同 shell 教训）：`docker start mzk-fixv5` 会自动跑 CMD（`build_integrated_clang.sh`），再手动 `docker exec` 一次 → 两个 `ld.lld` 同时写 `vmlinux.o` → 构建损坏（`notes-u.md:1252-1253`）。**只跑一次**。

### 2.5 推荐操作步骤

**Step 0 — 建立干净基线**
```bash
cd susfs-kernel-u/kernel-src
cp .config .config.docker-baseline
grep -E '^CONFIG_(LTO|LTO_CLANG|CFI_CLANG|CFI_CLANG_SHADOW|SHADOW_CALL_STACK|INIT_STACK_ALL_ZERO|PANIC_TIMEOUT)=' .config
# 期望：LTO=y LTO_CLANG=y CFI_CLANG=y CFI_CLANG_SHADOW=y SHADOW_CALL_STACK=y
#       INIT_STACK_ALL_ZERO=y PANIC_TIMEOUT=5
```

**Step 1 — 开启容器所需 bool**

直接文本编辑 `.config`（**不要用 `make menuconfig`/裸 `olddefconfig`**），改完同步到 `config_device_clang`：
```ini
CONFIG_SYSVIPC=y
CONFIG_POSIX_MQUEUE=y
CONFIG_IPC_NS=y
CONFIG_PID_NS=y
CONFIG_USER_NS=y
CONFIG_CGROUP_PIDS=y
CONFIG_CGROUP_DEVICE=y
CONFIG_DEVTMPFS=y
CONFIG_BRIDGE_NETFILTER=y
CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y
```
> 依赖关系已核对：开 `SYSVIPC=y` 或 `POSIX_MQUEUE=y` 后 `IPC_NS` 才在 Kconfig 中可选；两者都开最稳。

**Step 2 — 全量重建（Clang 11 + LTO + CFI）**

把改好的 `.config` 放进构建容器，跑一次集成构建：
```bash
cd susfs-kernel-u
docker start mzk-fixv5
docker cp kernel-src/.config mzk-fixv5:/work/kernel-src/.config
docker exec mzk-fixv5 bash /work/build_integrated_clang.sh
```
- 全量 LTO：约 3152 编译单元 ≈ 8 min，单线程 `ld.lld` 链接 ~96% CPU / 3.3 GB RSS，`make modules` 因 `compile.h` 更新会触发一次完整重链（15–20 min），这是正常的（`notes-u.md:141-143,351-353`）
- **只跑一次**；构建期间不要从主机编辑 `kernel-src` 下的文件（`notes-u.md:321-324`）

**Step 3 — CRC 门禁**
```bash
cd susfs-kernel-u
python3 stock_required.py stock-modules/all --flat
python3 crc_gate.py kernel-src/Module.symvers    # 必须 CRC_GATE=PASS
```
若 FAIL：检查 `__cfi_slowpath` / `module_layout` 是否 MISSING/BAD → 多半是 LTO/CFI 被关，回 Step 0 恢复基线重编。

**Step 4 — 设备侧内核能力自检（无需刷机）**
```bash
adb push kernel-src/arch/arm64/boot/Image /data/local/tmp/mzk_new/Image
adb shell su -c 'cat /proc/cgroups | grep -E "pids|devices"'
adb shell su -c 'grep -E "overlay|devtmpfs" /proc/filesystems'
adb shell su -c 'ls /proc/self/ns/'
```
预期：当前内核里 `pids`/`devices` 仍 `enabled=0`（因为还没刷），刷入后应为 `1`；`overlay` 已在 `/proc/filesystems`。

**Step 5 — 打包 boot 并临时试跑**

⚠️ **重要修正**：**必须用 `make_boot.sh`（保留当前 boot_b 的 KSU ramdisk），不要用 `repack_boot.sh`**。
- `repack_boot.sh` 会执行 `magiskboot cpio ramdisk.cpio "restore"`，把 ramdisk 恢复成 stock —— 这会**丢掉 KSU  userspace（ksu_config / ksud / init wrapper）**，导致内置 KSU 驱动无法 crowning、失去 root（`notes-u.md:1288-1308,1332,1377`）。
- `make_boot.sh` 直接用当前 boot_b 解包出的 ramdisk（就是 KSU 版）+ 新 Image 重打包，正是我们需要的。

```bash
# 设备侧：用当前 KSU ramdisk + 新 Image 重打包
adb shell 'su -c "sh /data/local/tmp/mzk_repack/make_boot.sh /data/local/tmp/mzk_new/Image docker-test"'
adb pull /data/local/tmp/mzk_repack/work/new-boot.img ./boot-docker-test.img
# 临时试跑（重启即还原，最安全）
adb reboot bootloader
fastboot boot boot-docker-test.img
```
启动后验证：
```bash
adb shell su -c 'uname -r; cat /proc/cgroups | grep -E "pids|devices"; /data/adb/ksud -V'
adb shell su -c 'dmesg | grep -iE "check_version|rejecting|cfi"'
```
确认：(1) `pids`/`devices` 显示 `enabled=1`；(2) stock 模块无 `check_version` 拒绝；(3) KSU manager 正常 crowning、root 可用。全部通过后再 `fastboot flash boot_b boot-docker-test.img` 落盘。

### 2.6 回滚

| 目标 | 操作 |
|---|---|
| 退回当前内核 #29（root 保持） | `fastboot flash boot_b boot-shellsu-adbonly.img` |
| 退回 #27 / #26 | `boot-manager-uapi5.img` / `boot-ksu-final.img` |
| 完全回到 Magisk | `boot_b_preflash-magisk31.img` |
| 原厂无 root | `boot-vanilla-test.img` |
| 临时试跑 | `fastboot boot <img>`（重启还原） |

---

## 3. Ubuntu arm64 rootfs 构建

### 3.1 方案选择：官方 base tarball（推荐）

用 Canonical 官方 `ubuntu-base` 最小根文件系统（~28 MB，无内核无 bootloader，专为 chroot 设计），比 `debootstrap`/`qemu-debootstrap` 简单可靠得多，无需交叉模拟、无需处理 arm64 apt keyring。

下载地址（放在 `/data/local/tmp/ubuntu/`，用代理或国内镜像）：
```
# Ubuntu 24.04 (noble)
https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04-base-arm64.tar.gz
https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/SHA256SUMS
# Ubuntu 22.04 (jammy)
https://cdimage.ubuntu.com/ubuntu-base/releases/22.04/release/ubuntu-base-22.04-base-arm64.tar.gz
```
国内镜像：`https://mirrors.lzu.edu.cn/ubuntu-cdimage/ubuntu-base/releases/24.04/release/`

> 建议 **24.04**：Docker CE 支持更好。若遇到 glibc/内核兼容问题退回 22.04。

### 3.2 构建 rootfs（推荐在 x86 Mac 上准备好再 push）

在 Mac 上用 `qemu-user-static` + binfmt 提前装好包，再整体 push 到手机：
```bash
# Mac 上
curl -O https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04-base-arm64.tar.gz
grep 'ubuntu-base-24.04-base-arm64.tar.gz' SHA256SUMS | sha256sum -c -
mkdir ubuntu-arm64 && sudo tar --numeric-owner -xzpf ubuntu-base-24.04-base-arm64.tar.gz -C ubuntu-arm64
# 装 qemu-aarch64-static 进 rootfs 以便 chroot 装包（macOS 上用 Docker 的 binfmt 或 Linux VM）
sudo cp /usr/bin/qemu-aarch64-static ubuntu-arm64/usr/bin/
sudo chroot ubuntu-arm64 /bin/bash
  apt update
  apt install -y ca-certificates curl gnupg iproute2 iputils-ping net-tools locales sudo dbus
  locale-gen en_US.UTF-8
  echo 'root:root' | chpasswd
  useradd -m -s /bin/bash ubuntu && echo 'ubuntu:ubuntu' | chpasswd && usermod -aG sudo ubuntu
exit
# 打包 push
cd ubuntu-arm64 && tar cpf ../ubuntu-rootfs.tar . && cd ..
adb push ubuntu-rootfs.tar /data/local/tmp/ubuntu/
```
> 如果嫌 Mac 上 chroot 麻烦，也可直接把 tarball push 到手机解压，再用手机 chroot 内 `apt`（此时是原生 arm64，无需 qemu，反而更快）。后续 apt 走国内 arm64 源 `http://ports.ubuntu.com/ubuntu-ports/`（不是 `archive.ubuntu.com`）。

### 3.3 放置位置：目录 vs ext4 镜像

| 方案 | 优点 | 缺点 |
|---|---|---|
| **目录**（`/data/local/tmp/ubuntu`） | I/O 最快，无嵌套文件系统，动态增长 | 继承宿主 FBE 权限/SELinux 特性，docker data-root 放这里会被 FBE 坑 |
| **ext4 loop 镜像**（`/data/ubuntu.img`） | 完整 Linux ext4 语义（uid/gid/xattr/ACL），可快照备份，Docker 友好 | ext4-on-F2FS 双层开销（实测顺序写 ~1.1 GB/s vs 直接 ~2.9 GB/s） |

**推荐**：rootfs 本身用 **ext4 loop 镜像**（Docker 在上面跑 overlay2 更稳），Docker 的 `data-root` 也放镜像内；若追求极致 I/O 可改目录方案。

```bash
# 设备上（root）
IMG=/data/local/tmp/ubuntu.img
MNT=/data/local/tmp/ubuntu-mnt
truncate -s 12G "$IMG"                          # 稀疏文件，不立即占满
mkfs.ext4 -F -O ^metadata_csum_seed -L UbuntuRoot "$IMG"
mkdir -p "$MNT"
mount -o loop,noatime "$IMG" "$MNT"
tar xpf /data/local/tmp/ubuntu/ubuntu-rootfs.tar -C "$MNT"
```
> `mkfs.ext4`/`losetup` 用 KernelSU BusyBox：`/data/adb/ksu/bin/busybox`（toybox 不全）。

---

## 4. chroot 环境搭建

### 4.1 核心认知

- chroot 只改变**文件系统视图**，网络栈与 Android 共享同一个 net namespace → 裸 IP 直连可用。
- **DNS 是唯一必须手动处理的点**：Android 用 netd/`net.dns*` property 解析，glibc 不认；必须写 chroot 自己的 `/etc/resolv.conf`。本机还要注意 v2rayNG：DNS 走了 TUN 隧道（`1.1.1.1` 在国内被封但经隧道可达），所以 resolv.conf 应写入能经 v2rayNG 解析的地址（见 6.3）。

### 4.2 挂载脚本 `mount-rootfs.sh`

```sh
#!/system/bin/sh
# /data/local/tmp/ubuntu/mount-rootfs.sh
ROOT=/data/local/tmp/ubuntu-mnt
IMG=/data/local/tmp/ubuntu.img
error() { echo "*** $1 ***"; exit 1; }

# 1. 挂载 rootfs（loop 镜像）
if ! grep -q " $ROOT " /proc/mounts; then
  [ -f "$IMG" ] || error "image missing"
  mkdir -p "$ROOT"
  mount -o loop,noatime "$IMG" "$ROOT" || error "mount image failed"
fi

# 2. 虚拟文件系统
mountpoint -q "$ROOT/proc"     || mount -t proc     proc     "$ROOT/proc"
mountpoint -q "$ROOT/sys"      || mount -t sysfs    sysfs    "$ROOT/sys"
mountpoint -q "$ROOT/dev"      || mount -o bind     /dev     "$ROOT/dev"
mountpoint -q "$ROOT/dev/pts"  || mount -t devpts   devpts   "$ROOT/dev/pts" -o gid=5,mode=620,ptmxmode=666
mountpoint -q "$ROOT/dev/shm"  || mount -t tmpfs    tmpfs    "$ROOT/dev/shm" -o rw,nosuid,nodev,mode=1777
mountpoint -q "$ROOT/run"      || mount -t tmpfs    tmpfs    "$ROOT/run"
mountpoint -q "$ROOT/tmp"      || mount -t tmpfs    tmpfs    "$ROOT/tmp"
mkdir -p "$ROOT/run/docker" "$ROOT/var/run" 2>/dev/null
ln -sf /dev/pts/ptmx "$ROOT/dev/ptmx" 2>/dev/null

# 3. cgroup / binfmt 暴露给 chroot（真正的 cgroup 布局配置见 5.2，需在私有 mount ns 中做）
mountpoint -q "$ROOT/sys/fs/cgroup" || mount -o bind /sys/fs/cgroup "$ROOT/sys/fs/cgroup"
[ -d /proc/sys/fs/binfmt_misc ] && mkdir -p "$ROOT/proc/sys/fs/binfmt_misc" && \
  mountpoint -q "$ROOT/proc/sys/fs/binfmt_misc" || \
  mount -t binfmt_misc binfmt_misc "$ROOT/proc/sys/fs/binfmt_misc" 2>/dev/null

# 4. DNS（写到 chroot 自己的 resolv.conf）
DNS1=$(getprop net.dns1); DNS2=$(getprop net.dns2)
[ -z "$DNS1" ] && DNS1=8.8.8.8
[ -z "$DNS2" ] && DNS2=1.1.1.1
printf 'nameserver %s\nnameserver %s\nsearch localdomain\n' "$DNS1" "$DNS2" > "$ROOT/etc/resolv.conf"

# 5. hostname（普通 chroot 与 Android 共享 UTS ns，若不想改宿主 hostname 用 unshare -u）
echo "ubuntu-chroot" > "$ROOT/etc/hostname"
grep -q ubuntu-chroot "$ROOT/etc/hosts" || echo "127.0.0.1 ubuntu-chroot" >> "$ROOT/etc/hosts"
```

### 4.3 进入 / 退出

```sh
#!/system/bin/sh
# enter.sh
/data/local/tmp/ubuntu/mount-rootfs.sh || exit 1
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
chroot /data/local/tmp/ubuntu-mnt /bin/bash -l
```
- 普通 `chroot` 即可满足 Docker（前提 cgroup 已按 5.2 配好）。
- 若想隔离 mount/UTS（卸载干净、hostname 不影响 Android）：
  ```sh
  unshare -m -u --mount-proc chroot /data/local/tmp/ubuntu-mnt /bin/bash
  ```
- **不要用 proot**：proot 没有 `CAP_NET_ADMIN`，bridge 建不起来，且不是真 Docker 运行时。

退出时先停 docker，再按逆序 umount（`/dev/pts` → `/dev/shm` → `/dev` → `/sys/fs/cgroup` → `/sys` → `/proc/sys/fs/binfmt_misc` → `/proc` → `/run` → `/tmp` → rootfs），最后 `losetup -D`。

---

## 5. Docker 在 chroot 内的安装与配置

### 5.1 安装（不用 systemd）

```bash
# 在 chroot 内（原生 arm64，无需 qemu）
apt update
apt install -y docker.io containerd runc
# 或用官方源装更新版（可选）
# curl -fsSL https://get.docker.com | sh
```
Docker **不需要 systemd**。systemd 只是 cgroup driver 的一个选项和 service 管理方式。chroot 里直接跑 `dockerd`，或用 openrc / supervisor 管理。

### 5.2 cgroup 布局（Android 14 混合布局的关键步骤）

**问题**：Android 10+ 用 `cgroups.json` 定义混合布局——v2 挂在 `/sys/fs/cgroup`（常只有 freezer），v1 控制器在非标准路径（`cpu`→`/dev/cpuctl`、`cpuset`→`/dev/cpuset`、`memory`→`/dev/memcg`、`blkio`→`/dev/blkio`）。而 Docker/runc 的 `cgroupfs` driver 期望经典布局：tmpfs 在 `/sys/fs/cgroup`，每个控制器一个子目录。

**关键**：`/sys/fs/cgroup` 与 Android 宿主共享，**必须先进入私有 mount namespace** 再操作，否则会破坏 Android 自己的 cgroup 布局：
```bash
unshare -m
mount --make-rprivate /
```

**Recipe A（Android 14 正确做法）**：绑定挂载 Android 已有 v1 层级 + 新挂缺失的控制器。
> 原理：一个 cgroup v1 子系统只能挂到一个层级。Android 已把 `cpu` 挂在 `/dev/cpuctl`，你再 `mount -t cgroup -o cpu` 会失败，只能 bind-mount。

```bash
#!/bin/bash
# mount-cgroups.sh —— 在私有 mount ns 内、chroot 的 /sys/fs/cgroup 上执行
CG=/sys/fs/cgroup
opts='rw,nosuid,nodev,noexec,relatime'
mkdir -p "$CG"
# 若 /sys/fs/cgroup 已是 cgroup2，先在其上盖 tmpfs（在私有 ns 内操作，不影响宿主）
mount -t tmpfs -o "$opts" cgroup_root "$CG" 2>/dev/null || true

# 绑定 Android 已有 v1 层级到 Docker 期望路径
[ -d /dev/cpuctl ] && { mkdir -p "$CG/cpu";     mount --bind /dev/cpuctl "$CG/cpu"; }
[ -d /dev/cpuset ] && { mkdir -p "$CG/cpuset";  mount --bind /dev/cpuset "$CG/cpuset"; }
[ -d /dev/memcg  ] && { mkdir -p "$CG/memory";  mount --bind /dev/memcg  "$CG/memory"; }
[ -d /dev/blkio  ] && { mkdir -p "$CG/blkio";   mount --bind /dev/blkio  "$CG/blkio"; }

# 新挂 Android 未附加的控制器（需内核已开对应 CONFIG）
for cg in cpuacct devices freezer pids; do
  mkdir -p "$CG/$cg"
  mount -t cgroup -o "${opts},${cg}" cgroup "$CG/$cg" 2>/dev/null || rmdir "$CG/$cg"
done

# 内存层级记账（systemd 惯例，Docker 需要）
[ -e "$CG/memory/memory.use_hierarchy" ] && echo 1 > "$CG/memory/memory.use_hierarchy"
```
> 若 `/dev/cpuctl` 实际是 `cpu,cpuacct` 合并挂载，则同时 bind 到 `$CG/cpu` 和 `$CG/cpuacct`，并从新挂循环里去掉 `cpuacct`。先 `cat /proc/cgroups` 和 `grep cgroup /proc/mounts` 看清楚本机实际布局再定。

❌ **不要用**社区常见的 "mount everything fresh" 脚本（FreddieOliveira/Wolf1098 gist 那种）：它在 Android 14 上 `/sys/fs/cgroup` 已是 cgroup2，`mountpoint -q` 会跳过 tmpfs，随后 `mount -t cgroup -o <cg>` 因子系统已附加而 EBUSY 失败。

### 5.3 daemon.json

```json
// /etc/docker/daemon.json
{
  "data-root": "/data/docker/lib/docker",
  "exec-root": "/data/docker/run/docker",
  "pidfile": "/data/docker/run/docker.pid",
  "hosts": ["unix:///var/run/docker.sock"],
  "storage-driver": "overlay2",
  "exec-opts": ["native.cgroupdriver=cgroupfs"],
  "iptables": false,
  "ip-masq": false,
  "bridge": "none",
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
```
- `data-root` 放 `/data/docker` **而非** `/data/data/<app>`：Android 对 `/data/data` 的挂载选项和 FBE 加密会破坏 overlayfs（报 `Required key not available`、卷名乱码）。
- `native.cgroupdriver=cgroupfs` 必须显式指定：chroot 无 systemd，默认 `systemd` driver 会失败。
- `iptables=false` + `bridge=none`：配合 host 网络，避免与 v2rayNG TUN 冲突（见第 6 节）。
- 若 overlay2 起不来，退回 `"storage-driver": "vfs"`（慢但一定能跑）。

### 5.4 启动 dockerd（无 systemd）

```bash
# 直接前台跑（调试用）
dockerd --storage-driver=overlay2 \
        --exec-opt native.cgroupdriver=cgroupfs \
        --iptables=false --data-root=/data/docker/lib/docker
# 后台（正式）
nohup dockerd > /var/log/dockerd.log 2>&1 &
echo $! > /run/dockerd.pid
```
若 `pivot_root` 失败（部分 Android chroot 布局）：`DOCKER_RAMDISK=true nohup dockerd ... &`（启用 NoPivotRoot，用 chroot 代替 pivot_root；隔离性略弱，仅在必要时用）。

也可用 openrc / supervisor 管理（见参考来源）——但对手机场景，`nohup` + KernelSU service 脚本足够。

### 5.5 验证

```bash
docker info | grep -E 'Storage Driver|Cgroup Driver|Backing Filesystem|Supports d_type'
docker run --rm hello-world
docker run --rm --network host arm64v8/alpine uname -m     # 应输出 aarch64
```
- Cgroup Driver 应显示 `cgroupfs`；Storage Driver `overlay2`（或 `vfs`）。
- **优先用 arm64 镜像**（`arm64v8/...` 或多架构镜像），原生全速。
- 若必须跑 amd64 镜像：注册 `qemu-user-static` + binfmt（`docker run --rm --privileged multiarch/qemu-user-static --reset -p yes`），但会很慢，非必要不做。

---

## 6. 网络与 v2rayNG 共存

### 6.1 冲突本质

- v2rayNG 通过 Android `VpnService` 建 TUN（`utun7788`），把 `0.0.0.0/0` 路由进自己的策略路由表，用 `protect()` 避免自身回环。**它不靠 iptables 重定向**。
- Docker bridge（`docker0` 172.17.0.0/16）+ iptables NAT/MASQUERADE 会往宿主 nat/filter 表插规则；而 Android 策略路由通常忽略 Docker 写入的 `main` 表 → bridge 容器"能起但没网"。
- 两者叠加还会导致代理泄漏或容器流量绕过/误入 TUN，行为不可预测。

### 6.2 策略 A（推荐）：host 网络

彻底禁用 Docker 网络管理，容器共享手机网络命名空间，v2rayNG TUN 自然接管所有流量：
```bash
docker run --rm -it --network host --dns 8.8.8.8 alpine
```
- 优点：零路由冲突，容器流量 100% 经 v2rayNG 隧道（代理行为明确）。
- 缺点：无 `-p` 端口映射、无网络隔离。对"手机上跑轻量服务"场景通常可接受。
- daemon.json 已配 `iptables=false` / `bridge=none` / `ip-masq=false`。

### 6.3 策略 B：保留 bridge + 手动修路由

若确实需要 `-p` 端口映射和网络隔离：
```bash
# dockerd 起来后，在宿主/Android 侧（注意：不要动 v2rayNG 的 utun7788 / table 2024！）
ip route add default via < WLAN网关 > dev wlan0
ip rule add from all lookup main pref 30000
# 手动补 NAT（Docker 因 iptables=false 不会加）
iptables -t nat -A POSTROUTING -s 172.17.0.0/16 ! -o docker0 -j MASQUERADE
iptables -A FORWARD -i docker0 -o wlan0 -j ACCEPT
iptables -A FORWARD -i wlan0 -o docker0 -m state --state RELATED,ESTABLISHED -j ACCEPT
```
- `--bip=172.18.92.1/24` 选一个不与 LAN / v2rayNG TUN 地址池重叠的网段。
- 换 Wi-Fi 后网关变化，需重跑 `ip route`/`ip rule`。
- `-p` 端口映射在 `iptables=false` 下依赖 `docker-proxy` 用户态二进制，缺失则失效——这是又一个优先用 host 网络的理由。

### 6.4 DNS（重要）

根 README 第五节：ColorOS 的 `CORE_DNS_OUT` nat 链把所有内网 DNS DNAT 到 `1.1.1.1`，国内直连不通，**必须经 v2rayNG 隧道**才能解析域名。因此：
- chroot 的 `/etc/resolv.conf` 写入 `8.8.8.8` / `1.1.1.1` 等公网 DNS，流量会经 v2rayNG TUN（host 网络模式下容器 DNS 查询走宿主 TUN，正常解析）。
- 用 `--dns 8.8.8.8` 给容器显式指定。
- **绝对不要 force-stop v2rayNG**（README 血泪教训：拆隧道 + 路由黑洞 + netd 状态机卡死，只能重启）。

---

## 7. 自启动与资源管理

### 7.1 KernelSU 自启动

KernelSU 模块机制与 Magisk 兼容：`/data/adb/modules/<id>/` 下放 `module.prop` + `service.sh`（late_start，非阻塞，最适合启动守护进程）。也可用全局脚本 `/data/adb/service.d/95-ubuntu-chroot.sh`（须 `chmod 755`）。

```sh
#!/system/bin/sh
# /data/adb/service.d/95-ubuntu-chroot.sh —— KernelSU late_start
ROOT=/data/local/tmp/ubuntu-mnt
sleep 15                                   # 等 /data 与 netd 就绪
# 1. 进私有 mount namespace 挂 rootfs + cgroups（见 4.2 / 5.2）
unshare -m --propagation private /data/local/tmp/ubuntu/init-chroot.sh || exit 0
# 2. 启动 dockerd（后台）
chroot "$ROOT" /bin/bash -lc '
  nohup dockerd > /var/log/dockerd.log 2>&1 &
'
```
> `post-fs-data.sh` 是阻塞阶段（≤10s，禁止 `setprop`），不适合启动 Docker；用 `service.sh` / `service.d`。

### 7.2 资源限制（8GB 手机 / SD888）

SD888 有严重的 sustained 功耗墙（约 15–20 分钟满载后 X1 大核降频甚至离线）。原则：

```bash
docker run -d \
  --memory=2g --memory-swap=2g \      # 禁容器 swap，避免 zRAM 压缩风暴
  --cpuset-cpus=4-5 \                 # 绑到中核，避开发热的 X1 大核
  --pids-limit=128 \
  --restart=unless-stopped \
  arm64v8/your-image
```
- 总容器内存控制在 ~4 GB（50–60%），给 Android 留 2–3 GB。
- 用 `cpuset-cpus` 绑核而非 `--cpus`（本内核 `SCHED_WALT=y` 导致 `CFS_BANDWIDTH` 无法开，`--cpus` 配额可能无效）。
- zRAM 用 lz4、size ≤50% RAM、swappiness 80–100；避免激进压缩导致"压缩→发热→降频→解压更慢"的恶性循环。
- 长期服务宁可稳定低负载，不要突发满载。

---

## 8. 验证清单与回滚

### 8.1 内核阶段（刷入前）
- [ ] `.config` 新增 10 项已开；LTO/CFI 五项仍为 y；Image ~45.8 MB
- [ ] `crc_gate.py` 输出 `CRC_GATE=PASS`（BAD=0, MISSING=0，`__cfi_slowpath` 在）
- [ ] `fastboot boot boot-docker-test.img` 能进系统
- [ ] `cat /proc/cgroups | grep -E 'pids|devices'` → `enabled=1`
- [ ] stock 模块无 `check_version` 拒绝；KSU manager 正常 crowning；root 可用

### 8.2 chroot / Docker 阶段
- [ ] `check-config.sh` 所有 Generally Necessary 为 OK
- [ ] chroot 内 `apt update` 能解析域名（DNS 正常）
- [ ] `docker info`：Cgroup Driver=cgroupfs，Storage Driver=overlay2/vfs
- [ ] `docker run --rm hello-world` 成功
- [ ] `docker run --rm --network host arm64v8/alpine uname -m` → aarch64
- [ ] 容器内 `curl` 外网 URLs 经 v2rayNG 隧道正常（对比宿主行为）
- [ ] 重启后 KernelSU service 自动拉起 chroot + dockerd

### 8.3 回滚速查
| 场景 | 操作 |
|---|---|
| 内核启动失败/模块拒载 | `fastboot flash boot_b boot-shellsu-adbonly.img`（#29，root 保持） |
| 临时试跑 | `fastboot boot <img>`，重启自动还原 |
| 配置漂移 | `cp .config.docker-baseline .config` 重编 |
| Docker 网络不通 | 改 `--network host`；确认未动 v2rayNG 隧道 |
| overlay2 失败 | daemon.json 改 `storage-driver=vfs` |

---

## 9. 风险与已知限制

1. **重编内核是主要风险**：新增 built-in bool 会改变内核体积/布局，必须过 CRC gate；本机有 strict CFI/CRC 约束和 config 漂移前科（`notes-u.md:1183-1198`）。严格按 2.4/2.5 流程可把风险降到最低。
2. **不要重跑 `integrate_u.sh` 而不同步基线**：它会 `cp config_device_clang .config`，覆盖你新加的配置（2.3）。
3. **`repack_boot.sh` 会丢 KSU root**：它恢复 stock ramdisk；必须用 `make_boot.sh` 保留 KSU ramdisk（2.5 Step 5）。
4. **`FAIR_GROUP_SCHED`/`CFS_BANDWIDTH` 不能开**：`SCHED_WALT=y` 调度器下不可兼得，`--cpus` 限额不可用，改用绑核（1.2）。
5. **cgroup 布局易错**：Android 14 混合布局 + 与宿主共享 `/sys/fs/cgroup`，必须在私有 mount ns 里用 Recipe A 绑定挂载；操作不当会破坏 Android 自身 cgroup（5.2）。
6. **网络与 v2rayNG 强耦合**：bridge 方案会与 TUN/策略路由冲突且可能代理泄漏；优先 host 网络。绝对不要 force-stop v2rayNG（6.4）。
7. **性能上限**：SD888 发热降频明显，8GB 内存需给 Android 留余量；arm64 镜像原生跑，amd64 模拟很慢（7.2）。
8. **Docker cgroup v1 已进入废弃期**：Docker Engine 29（2025-11）宣布弃用 cgroup v1（保留到 ~2029）。本方案用 cgroup v1 是 Android 混合布局下的务实选择，长期可关注 v2 支持。

---

## 10. 参考来源

**权威**
- runc `check-config.sh`：https://github.com/opencontainers/runc/blob/main/script/check-config.sh
- runc `libcontainer/SPEC.md`（cgroup 层级要求）：https://github.com/opencontainers/runc/blob/main/libcontainer/SPEC.md
- Docker `dockerd` CLI 参考：https://docs.docker.com/reference/cli/dockerd/
- Docker OverlayFS 驱动前置条件：https://docs.docker.com/engine/storage/drivers/overlayfs-driver/
- tianon/cgroupfs-mount：https://github.com/tianon/cgroupfs-mount
- AOSP cgroups.json 抽象层：https://source.android.com/docs/core/perf/cgroups
- KernelSU 官方模块指南：https://kernelsu.org/guide/module.html
- Ubuntu Base 24.04 下载：https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/
- Docker 资源限制：https://docs.docker.com/config/containers/resource_constraints/
- Docker cgroup v1 废弃说明：https://docs.docker.com/engine/deprecated/

**社区实战**
- Docker on Android（cgroup 挂载 + dockerd wrapper + 网络修复 gist）：https://gist.github.com/Wolf1098/a050bf80440a6c162a7b6f7d63a58078 、 https://gist.github.com/FreddieOliveira/efe850df7ff3951cb62d74bd770dce27
- DockRoot（KernelSU 下跑 OCI 镜像，仅 host 网络）：https://github.com/xyouo/dockroot/
- XDA 支持 Docker 的 Android 内核（ANDROID_PARANOID_NETWORK 等）：https://xdaforums.com/t/kernel-a16-raphael-antigravity-kernel-with-docker-support-for-raphael.4769126/
- multiarch/qemu-user-static：https://github.com/multiarch/qemu-user-static
- Android chroot DNS 更新脚本：https://gist.github.com/Geofferey/e78e7cdf448b2c98968d36f631e911f7
- SD888 发热分析：https://tsight.io/articles/18723744

**本地一手资料**
- `susfs-kernel-u/README-u.md`、`susfs-kernel-u/notes-u.md`（内核构建全过程、CFI/CRC、bootloop 根因）
- `susfs-kernel-u/kernel-src/.config`（当前内核配置实测）
- 根 `README.md`（设备现状、v2rayNG 网络基础设施）
