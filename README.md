# 真我 GT (RMX2202) 自编译内核 + Play Integrity 通关记录

> **设备**：真我 GT / realme GT / RMX2202 / 骁龙 888 (SM8350, lahaina) / Android 14 (ColorOS 14)
> 固件 `RMX2202_14.0.0.1700(CN01)`，slot `_b`，bootloader 已解锁
>
> **成果**：自编译 5.4.254 内核（KernelSU-Next v3.4.2 + SUSFS v1.5.5 内置）+
> NeoZygisk + PIFork + TrickyStoreOSS，Play Integrity **DEVICE 判定通过**
> （`MEETS_DEVICE_INTEGRITY`）
>
> 本仓库只包含**文档、脚本、补丁和配置**。不含 keybox（含私钥）、boot 镜像、
> 内核源码树（体积超限）。按文档可自行复现构建。
>
> **2026-12-03 新增**：[`docker-chroot-research/`](docker-chroot-research/) —— Ubuntu 24.04.5 + Docker 24.0.9 + SSH，KSU service.d 开机自启，已真实重启验证。

---

## 一、结论速览

### ✅ DEVICE 判定已通过

```
deviceRecognitionVerdict: ["MEETS_DEVICE_INTEGRITY"]
```

**关键修复点**：PIFork 的 `spoofProvider=0`。

长期 NO_INTEGRITY 有**两个独立根因**，必须同时解决：

| 根因 | 现象 | 修复 |
|---|---|---|
| **A. 网络不通** | `Finsky: net::ERR_NAME_NOT_RESOLVED` — PI 请求根本没到 Google，此前所有"判定失败"的证据都无效 | 修复 DNS/隧道（见第五节） |
| **B. 配置冲突** | PIFork `spoofProvider=1` 在 DroidGuard 内替换 KeyStore Provider，与 TrickyStore 在 keystore2 的伪造**叠加** → 证书链不一致 | 改 `spoofProvider=0` |

A/B 严格验证（spoofProvider 1→0→1→0）：
`NO_INTEGRITY` → `MEETS_DEVICE_INTEGRITY` → `NO_INTEGRITY` → `MEETS_DEVICE_INTEGRITY`，
重启后仍成立。

### ❌ STRONG 本机结构上不可达

- KeyMint **无 IRemotelyProvisionedComponent HAL**（`HARDWARE_TYPE_UNAVAILABLE`）
  → 无法自签发合法 RKP keybox
- 收割型 keybox（TAKR 等）叶子证书**身份匿名**，设备身份只存在于 Google 服务端
  provisioning 记录 → 跨设备使用被服务端拒绝
- STRONG 需要设备自身被 Google 签发的 RKP key，本机不具备

### ⚪ App 判定 UNRECOGNIZED_VERSION 无关紧要

SPIC 是侧载安装（`installerPackageName=pc`），Play 商店 listing 是 2023 年的，
Google 无法识别版本 → `appRecognitionVerdict` 为 `UNRECOGNIZED_VERSION`。
这不影响 device verdict。

## 二、目录结构

```
.
├── README.md                       ← 本文档
├── configs/
│   └── pif_custom_passing_20261201.prop   ← ★ 通过 DEVICE 的 PIF 配置（可直接用）
├── notes/
│   ├── evidence-log.md             ← 2026-11-29 TrickyStore 调试证据链（历史存档）
│   └── build-log-AndroidT-archived.md     ← AndroidT 5.4.147 首次尝试存档
├── docker-chroot-research/         ← ★ Ubuntu chroot + Docker + SSH 实施记录（2026-12-03）
│   ├── README.md                   ← 总览/快速上手/四个核心问题
│   ├── 最终报告.md                 ← 完整实施报告
│   └── scripts/device/             ← pivot_root / 自启 / 扩容 / SSH 脚本
├── kernel/                         ← 内核工作区（文档/脚本/补丁）
│   ├── README-u.md                 ← ★ 内核构建说明（工具链/CFI/bootloop 根因）
│   ├── notes-u.md                  ← ★ 内核调试全过程（最重要，70KB）
│   ├── kernel-modifications/       ← ★ 实际内核改动
│   │   ├── 0001-susfs-ksu-integration.patch  ← KSU/SUSFS 集成 patch
│   │   ├── susfs.c / susfs.h / susfs_def.h   ← SUSFS 新增文件
│   │   └── kernelsu/               ← KernelSU-Next 内置驱动（含 UAPI 5 等修复）
│   ├── ksun-driver-adapted/        ← KSU-Next 5.4 适配驱动源码
│   ├── ksun-patches/               ← KSU-Next 补丁
│   ├── susfs-patch/                ← SUSFS v1.5.5 补丁
│   ├── crc_gate.py / crc_check.py  ← 刷机前 CRC 门禁（关键！）
│   ├── stock_required.py           ← 解析 stock .ko 符号需求
│   ├── integrate_u.sh              ← SUSFS+KSU 集成脚本
│   ├── build_*.sh                  ← 各阶段构建脚本
│   ├── repack_boot.sh / make_boot.sh ← boot 重打包
│   └── Dockerfile.clang11          ← Clang 11 构建环境
├── scripts/
│   ├── check_manager_sig.py        ← 校验 manager APK 签名（复刻内核 apk_sign.c）
│   ├── ts_diag.sh                  ← TrickyStore daemon 诊断
│   └── ts_start_verify.sh / ts_swap_*.sh
├── autopif/                        ← Pixel Canary 指纹生成器（osm0sis）
├── keybox-tools/                   ← keybox 校验工具、TAKR 下载脚本
└── magisk31-zygisk/                ← Magisk 方案存档（已弃用，仅留笔记）
```

## 三、设备当前状态

| 组件 | 版本/配置 |
|---|---|
| 内核 | `5.4.254-qgki-ga66849e0710c-dirty`（自编译，#29） |
| root | **KernelSU-Next v3.4.2**（uapi 5，内置驱动，非 LKM） |
| manager | 包名 `kqvdie.zeykvw.hpbcyd`，v3.4.2-spoofed |
| SUSFS | v1.5.5（bridge 内置） |
| Zygisk | NeoZygisk v2.4 (289) |
| PIFork | v19，指纹 `shiba_beta` CANARY |
| TrickyStoreOSS | v3.1.0-201-CI |
| tee_status | `AVAILABLE / teeBroken=false`（真实 TEE 可用） |
| target.txt | 6 个包全带 `!`（强制生成证书） |
| 模块 | hosts / playintegrityfix / tricky_store / zygisksu |

## 四、内核工作要点

完整过程见 [`kernel/notes-u.md`](kernel/notes-u.md)，这里只列关键结论。

### 为什么必须自编译

通用 GKI 预编译内核（WildKernels/SukiSU）不可用——本机是 qgki 非 AOSP GKI，缺 qcom 符号。
必须用 realme 同源码树 + **Clang 11 + LTO + CFI**：设备 stock 模块带 CFI 插桩，
`__crc_module_layout` 必须与 stock 完全一致，否则所有 vendor 模块拒载 → bootloop。

### 已解决的四个关键问题

**1. execve ABI 错位导致 bootloop**

`fs/exec.c` 用旧版 KSU 的 5 参数签名调用 3 参数的 `ksu_handle_execve_sucompat`，
`regs=NULL` 空指针解引用。execve 是 init 的第一个 syscall，内核在能写日志前就 panic。
修复：移除 in-tree hook（KSUN 已由 syscall dispatcher 处理）。

**2. UAPI 版本不匹配**

内核驱动是 dev 分支 uapi 6，设备 ksud/manager 是 uapi 5 → ksud 启动即 `bail!`，
boot 事件全部 skip，模块脚本从未执行。
修复：`KERNEL_SU_UAPI_VERSION` 6→5（uapi 6 相对 5 仅新增 ioctl，纯增量）。

**3. manager 无法 crowning**

本 5.4 树裁掉了 pkg_observer，builtin 路径又不调 `track_throne`，
`ksu_manager_appid` 永远无效 → manager 显示"不支持 | 未集成"。
修复：`on_post_fs_data` 和 `on_boot_completed` 都补 `track_throne(false)`。

**4. allow_shell 暴露面**

manager 无交互式 su 弹窗，不能关 allow_shell（否则永久失去 root 通道）。
改用 `KSU_FEATURE_SHELL_SU_ADB_ONLY`（默认开启）——只有 adbd 或 KSU root 进程的
后代才能 su，堵住 shell uid 提权路径。

### 构建流程

```bash
# 1. 准备源码树（realme GPL 发布 + vendor 源码补齐悬空符号链）
#    见 kernel/README-u.md

# 2. Clang 11 + LTO + CFI 构建 vanilla
docker build -f kernel/Dockerfile.clang11 -t mzk-kbuild-c11 .
docker run --rm -v "$PWD":/work -w /work mzk-kbuild-c11 bash /work/build_clang.sh

# 3. 集成 KSU + SUSFS
bash kernel/integrate_u.sh

# 4. CRC 门禁（不可跳过！）
python3 kernel/stock_required.py stock-modules/all --flat
python3 kernel/crc_gate.py kernel-src/Module.symvers
# 必须 CRC_GATE=PASS 才能刷机

# 5. 构建 + 重打包 boot
bash kernel/build_integrated_clang.sh
bash kernel/repack_boot.sh
```

**门禁说明**：`stock-modules/all` 顶层 99 个 .ko 才是门禁对象（vermagic 带 `-qgki-`，
`module_layout=0xdc7fd1bf`）。CRC 不过就刷机 = 必 bootloop。

## 五、网络环境（重要教训）

**v2rayNG 是这台设备的网络基础设施，不是可选代理。**

- ColorOS 的 `CORE_DNS_OUT` nat 链把所有内网 DNS 查询 DNAT 到 `1.1.1.1`
- 1.1.1.1 在国内被封 → 不走隧道就**解析不了任何域名**
- v2rayNG 用 TUN 模式（`utun7788` / 198.18.0.1/15），
  `ip rule 1000: fwmark 0x1 lookup 2024`

**踩坑**：`am force-stop com.v2ray.ang` 会拆掉隧道并留下路由黑洞，
导致手机彻底断网且 netd 状态机卡死（网络对象停在 `EXITING`），
**只能重启恢复**。任何测试都不要动 v2rayNG 的进程、隧道或路由规则。

**另注**：这台机器 ColorOS 的 netd 偶发把 wlan0 网络标成"曾验证但当前未验证"
（`sla_wlan0_snat` 计数器为 0），表现为网关通、外网全丢包。
`svc wifi disable/enable` 让 netd 重建网络即可恢复。

## 六、常用命令

```bash
# 内核/root 状态
adb shell su -c 'uname -r; /data/adb/ksud -V; /data/adb/ksud feature get shell_su_adb_only'

# TrickyStore 注入确认
adb shell su -c 'pidof TrickyStoreOSS; grep -c TrickyStoreOSS /proc/$(pidof keystore2)/maps'
adb shell su -c 'cat /data/adb/tricky_store/tee_status'

# 强刷完整性缓存后重测
adb shell su -c 'am force-stop com.google.android.gms com.android.vending'
adb shell su -c 'kill -9 $(pidof com.google.android.gms.unstable)'

# 网络诊断（不要 force-stop v2rayNG）
adb shell su -c 'ip link show utun7788; ip route show table 2024'
adb shell su -c 'dumpsys dnsresolver | grep -A5 "NetId"'
```

## 七、回滚路径

本仓库不含 boot 镜像，需从自己的备份恢复：

| 目标 | 操作 |
|---|---|
| 上一版内核 | `fastboot flash boot_b <上一版>.img` |
| 完全回到 Magisk | `fastboot flash boot_b <magisk备份>.img` |
| 原厂内核（无 root） | `fastboot flash boot_b <vanilla>.img` |

临时试跑不落盘：`fastboot boot <img>`（重启即还原）。

**刷机前必须**：

1. `crc_gate.py` 通过
2. boot_b 有完整备份（`dd if=/dev/block/by-name/boot_b of=backup.img`）
3. 确认 slot：`getprop ro.boot.slot_suffix`

## 八、免责声明

本项目仅用于**自有设备的系统研究与学习**。涉及 root 隐藏、Play Integrity 判定机制、
内核编译等内容，属于 Android 安全研究范畴。

- 刷机有风险，变砖/丢数据自负
- 请勿用于绕过第三方服务的风控或从事违法活动
- 仓库不含任何 keybox 私钥、设备凭证或他人数据
- 涉及的商标（realme、Google、Android）归各自所有者

## 九、已知限制

- **STRONG 判定**：结构上不可达（见第一节）
- **X (Twitter) 登录**：DEVICE 通过后未重新实测，X 是否接受 DEVICE 判定社区说法不一
- **SUSFS 检测**：内核级隐藏已启用，未做针对性检测验证
- **Shamiko**：KSU 下不适用，已由 SUSFS + NeoZygisk 替代

## 十、Ubuntu chroot + Docker + SSH（2026-12-03）

详见 [`docker-chroot-research/README.md`](docker-chroot-research/README.md) 与
[`docker-chroot-research/最终报告.md`](docker-chroot-research/最终报告.md)。

| 项目 | 结果 |
|---|---|
| Ubuntu | 24.04.5 LTS arm64，ext4 镜像 `/data/local/tmp/ubuntu.img`（20G 稀疏，实际约 729 MB）|
| Docker | 24.0.9，vfs，cgroup v2 + cgroupfs；hello-world、PID/net/bind/cgroup 验证通过 |
| SSH | OpenSSH 9.6p1，端口 22，root 仅公钥登录；本机连接成功 |
| 自启 | KSU `service.d` → `95-docker-autostart.sh` → `20-docker-pivot.sh` → Docker + `40-ssh-start.sh`；真实重启验证通过 |

三个关键结论：

1. **应用卡启动界面 = 测试脚本挂载 cgroup v1 控制器**：cgroup v1 控制器绑定是全局的，
   会把 ColorOS 的 `devices`/`pids` 从 cgroup2 拉走，Zygote `createProcessGroup()` EACCES → SIGABRT。
   宿主机禁止挂 cgroup v1，Docker 走 cgroup v2。
2. **dockerd/runc 卡点 = SUSFS 隐藏 mnt_id ≥ 100000 的挂载**：用
   `unshare -m` + `pivot_root` + 全新 proc + data-root 放 `/data`（mnt_id 可见）解决。
3. **`fastboot boot` 不应用 DTBO**：临时引导会缺充电/Type-C DT 节点，导致充电/USB/adb 假故障；
   验证 Android 行为必须 `fastboot flash boot_b` + 正常重启。

```bash
# 进入 Ubuntu
adb shell
su -c 'chroot /data/local/tmp/ubuntu-mnt /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin HOME=/root /bin/bash'

# 手动启动 Docker + SSH（开机自启会自动执行）
su -c 'sh /data/local/tmp/ubuntu/20-docker-pivot.sh'

# 扩容 rootfs
su -c 'sh /data/local/tmp/ubuntu/31-ubuntu-grow.sh 30G'

# SSH
ssh -p 22 -i ~/.ssh/id_rsa root@<手机IP>
```
