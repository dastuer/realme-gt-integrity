# realme GT (RMX2202) — Ubuntu chroot + Docker + SSH 实施记录

> 在 Android 14 (ColorOS 14) 的真我 GT 上，基于自编译 KernelSU-Next + SUSFS 内核，
> 用 chroot + pivot_root 的方式运行完整 Ubuntu 24.04.5 和 Docker 24.0.9，并通过 SSH 远程登录。
>
> 实施日期：2026-12-02 ~ 2026-12-03
> 设备：realme GT / RMX2202 / Snapdragon 888 (SM8350, lahaina) / Android 14 / slot `_b`

---

## 一、最终结果

| 项目 | 结果 |
|---|---|
| Ubuntu | 24.04.5 LTS arm64，rootfs 位于 `/data/local/tmp/ubuntu.img`（ext4，20G 稀疏镜像，实际占用约 729 MB）|
| Docker | 24.0.9（静态二进制），storage driver `vfs`，cgroup v2 + `native.cgroupdriver=cgroupfs` |
| Docker 验证 | `docker run --rm hello-world` → `Hello from Docker!`；PID namespace、bind mount、host network、cgroup 全部实测通过 |
| SSH | OpenSSH 9.6p1，端口 22，root 公钥登录（禁用密码）；本机 `ssh` 连接成功 |
| 开机自启 | KSU `service.d` → `95-docker-autostart.sh` → `20-docker-pivot.sh` → Docker + `40-ssh-start.sh`；真实重启验证通过 |
| 内核 | 自编译 5.4.254 qgki（KernelSU-Next v3.4.2 + SUSFS v1.5.5），容器配置 D + CRC bypass，boot_b 已刷入 |

真机重启验证日志（`/data/local/tmp/ubuntu/autostart.log`）：

```text
=== 2026-12-02 23:59:21 docker autostart begin ===
DOCKER_READY_2s
 Server Version: 24.0.9
 Storage Driver: vfs
 Cgroup Driver: cgroupfs
 Cgroup Version: 2
 Operating System: Ubuntu 24.04.5 LTS
DOCKER_PIVOT_DONE
SSHD_READY
=== 2026-12-02 23:59:28 docker autostart end rc=0 ===
```

SSH 实测：

```text
$ ssh -p 22 -i ~/.ssh/id_rsa root@192.168.10.108
SSH_OK_AFTER_REBOOT
PRETTY_NAME="Ubuntu 24.04.5 LTS"
CONTAINER ID   IMAGE     COMMAND   CREATED   STATUS   PORTS   NAMES
```

---

## 二、四个核心问题与解法

### 1. 应用全部卡启动界面：不要挂载 cgroup v1 控制器

现象：抖音、v2rayNG 等大部分应用卡在启动界面并 SIGABRT。

```
JNI FatalError called: (com.ss.android.ugc.aweme)
com_android_internal_os_Zygote.cpp:1871: createProcessGroup(10279, 0) failed: Permission denied
```

根因：早期测试脚本 `15-host-cgroups.sh` 在 su 的 mount namespace 里挂载了全部 cgroup v1 控制器。
cgroup v1 控制器绑定是**全局**的，ColorOS 的 `devices`/`pids` 控制器被从 cgroup2 拉走后，
Zygote 的 `createProcessGroup()` 返回 EACCES，应用在首帧前被 SIGABRT。

结论：**宿主机绝不要挂 cgroup v1 控制器**。Docker 只使用 cgroup v2。

### 2. dockerd/runc 找不到父挂载：SUSFS 隐藏 mnt_id ≥ 100000

源码证据：

- `include/linux/susfs_def.h`：`#define DEFAULT_SUS_MNT_ID 100000`
- `fs/namespace.c`：ksu 域进程创建的挂载使用 `susfs_mnt_alloc_id()`，id 从 100000 起
- `fs/proc_namespace.c::show_mountinfo()`：`if (r->mnt_id >= DEFAULT_SUS_MNT_ID) return 0;` 无条件跳过

因此普通 chroot/loop 挂载在 mountinfo 中不可见，runc 报
`could not find parent mount of /var/lib/docker/vfs/dir/<id>`。

解法（已固化在 `20-docker-pivot.sh`）：

1. `unshare -m` 建私有 mount namespace；
2. 把 rootfs 直接 `pivot_root` 成 namespace 根（不要普通 chroot）；
3. pivot 后重新挂一份全新 `proc`；
4. Docker `data-root` 放到启动时就存在的 `/data` 挂载上（mnt_id < 100000，可见）；
5. 只 bind `/sys`、`/dev`，绝不挂 cgroup v1。

### 3. `fastboot boot` 不应用 DTBO：充电/USB 消失不是内核问题

用 `fastboot boot boot-docker-test.img` 临时启动时，DTBO overlay 不生效，充电/Type-C 的 DT 节点缺失，
导致 `/sys/class/power_supply` 为空、USB gadget 不枚举、adb 消失。
把同一镜像 **flash 到 boot_b 并正常重启** 后一切恢复。

结论：验证 Android 运行时行为必须 `fastboot flash boot_b` + 正常重启，不要只 `fastboot boot`。

### 4. 最小 rootfs 的坑：`/dev/null` 是普通文件 + 缺 gpgv

- 从 macOS 打包 rootfs 时 `/dev/null` 被解包成普通文件（mode 644），`apt-key` 报
  `cannot create /dev/null: Permission denied`。启动脚本中 `mount --rbind /dev <rootfs>/dev` 解决。
- 最小 rootfs 缺 `gpgv`，apt 无法验证签名；先手动安装 `gpgv` .deb，之后 apt 正常。
- `apt` DNS 对 `ports.ubuntu.com` 偶发失败时，在 `/etc/hosts` 固定其 IP（91.189.91.103 / 91.189.92.19）；
  `mirrors.tuna.tsinghua.edu.cn` 在当前网络下不可解析，已停用。

---

## 三、目录结构

```
docker-chroot-research/
├── README.md                       ← 本文档
├── 方案A-实现调研.md               ← 实施前调研（内核配置/方案对比）
├── 实施日志.md                    ← 逐阶段实施记录、CRC 诊断过程
├── 最终报告.md                    ← 完整最终报告（含所有踩坑细节）
├── check-config.sh                ← runc 官方内核配置检查工具
├── kernel-config-baseline.config  ← 原 #29 内核配置基线
├── kernel-config-docker-minimal.config ← 实测容器配置（6 项 bool）
├── module.c.orig                  ← 原始 module.c（CRC bypass 前）
├── rootfs/SHA256SUMS              ← Ubuntu base rootfs 校验和
└── scripts/
    ├── apply_docker_config.py     ← 幂等容器配置修改（带 ABI 漂移守卫）
    ├── apply_test_config.py       ← 二分测试配置工具（变体 A/B/C/D）
    ├── patch_kernel_crc_bypass.py ← CRC bypass 内核补丁（可重放）
    ├── clean_for_rebuild.sh       ← 重建前清理
    ├── package-boot.sh            ← 用设备 KSU ramdisk 打包 boot.img
    ├── verify-booted-kernel.sh    ← 启动后只读验证
    └── device/
        ├── 20-docker-pivot.sh     ← ★ 启动 Docker（pivot_root 方案）
        ├── 31-ubuntu-grow.sh      ← 扩容 rootfs 镜像
        ├── 40-ssh-start.sh        ← 启动 sshd
        ├── 95-docker-autostart.sh ← KSU service.d 开机自启
        └── ...                    ← 历史测试/诊断脚本（00~19、debug-*）
```

> ⚠️ `scripts/device/` 里的 `15-host-cgroups.sh`、`02-setup-cgroups.sh` 等早期脚本仅作历史记录，
> **不要再运行**：它们会挂载 cgroup v1 控制器，导致 ColorOS 应用全部卡启动界面。
> 当前生产脚本只有 `20-docker-pivot.sh`、`31-ubuntu-grow.sh`、`40-ssh-start.sh`、`95-docker-autostart.sh`。

## 四、设备端快速使用

```bash
# 进入 Ubuntu
adb shell
su -c 'chroot /data/local/tmp/ubuntu-mnt /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin HOME=/root /bin/bash'

# 手动启动 Docker + SSH（开机自启时会自动执行）
su -c 'sh /data/local/tmp/ubuntu/20-docker-pivot.sh'

# 扩容 rootfs（当前 20G，可继续扩）
su -c 'sh /data/local/tmp/ubuntu/31-ubuntu-grow.sh 30G'

# 仅启动 SSH
su -c 'sh /data/local/tmp/ubuntu/40-ssh-start.sh'
```

从局域网连接：

```bash
ssh -p 22 -i ~/.ssh/id_rsa root@<手机IP>
```

## 五、未提交到仓库的大文件

以下为本地测试产物，体积较大/含设备相关二进制，不纳入 Git；校验和如下：

| 文件 | 大小 | MD5 | SHA256 |
|---|---|---|---|
| `boot-docker-test.img` | 192 MiB | `b4875a609fe42694d58affacd349de0e` | `d993ce09a8723efe018696649224491cf367c7aadeb419e9364ccf4bcb83b83d` |
| `Image.docker-tested` | 44 MiB | `091d463bf2f362790354fc349aaf7eab` | `8525ce9399eb0fc6af258b0e1f4c3b69c40ae30d89f10dc0824f6c2c0b102aed` |
| `Image.kernel29.backup` | 44 MiB | `8a62da54b38169b159367bf8a67bc54f` | `0c2650b8e7672c35a6a0121e634807e474df738e418f9821fbc11af8bd64f705` |
| `Module.symvers.kernel29.backup` | 833 KiB | `747ecc12370e576dfb93bf945f581e48` | `77a9e1106ed5585f2efa9073d2b3babb6a59f76d121e89b01d264389b3ab0bca` |
| `susfs-kernel-u/boot-shellsu-adbonly.img` | — | `849d239622ad352ac2dca06a57d24e51` | `6f7ad53806241d222e8a24f14b12bac651155ce2347894d97b13c909cf4a0248` |

`rootfs/ubuntu-base-24.04.5-base-arm64.tar.gz` 可从 Ubuntu 官方 ports 镜像下载；
Docker 24.0.9 静态包在 `downloads/docker-24.0.9.tgz`（本仓库不包含）。

## 六、重要注意事项

1. **任何测试都不要动 v2rayNG 的进程、隧道或路由规则**——这台设备的网络依赖它的 TUN；
   force-stop 会导致断网 + netd 状态机卡死，只能重启恢复。
2. 不要在宿主机挂载任何 cgroup v1 控制器，否则所有 Android 应用会卡启动界面。
3. 验证 Android 行为必须 flash boot_b + 正常重启；`fastboot boot` 不加载 DTBO，充电/USB 会假故障。
4. Docker Hub 在本机被 DNS 污染，拉镜像使用 `docker.m.daocloud.io` mirror 或 `docker.1panel.live`。
5. 当前镜像 20G 为稀疏文件，`ls -l` 的 20G 不是实际占用；`du -h` 约 729M。
