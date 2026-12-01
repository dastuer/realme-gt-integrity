# SuSFS + KernelSU-Next 自编译内核 — RMX2202 (realme GT, lahaina/qgki 5.4)

> 目标:内核级 root(KSU-Next 手动 syscall 钩子)+ SuSFS 全家桶,替代 Magisk root,
> 针对 DroidGuard 的 BASIC 层环境检测做内核级隐藏。
> 回滚保障:boot_b 双备份(Magisk 31 patched)+ fastboot boot 临时试跑不落盘。

## 一、为什么必须自编译(侦察结论 2026-11-29)

| 事实 | 来源 | 推论 |
|---|---|---|
| 内核 `5.4.254-qgki-gd4cf24744491`,CONFIG_MODVERSIONS=y,378 个 vendor 模块 | 设备实测 | vermagic 带 modversions,模块 CRC 强校验 |
| vermagic 前缀在 MODVERSIONS 内核下被忽略(只比尾部) | kernel/module.c `same_magic()` 实读 | 版本号 147 vs 254 不影响模块加载字符串比对 |
| 真门槛 = 符号 CRC;子版本=稳定回溯,techpack API CRC 大概率稳定 | LTS 稳定策略 | 可赌,fastboot boot 试跑零风险验证 |
| 通用 GKI 预编译内核(WildKernels/SukiSU)不可用 | qgki 非 AOSP GKI,缺 qcom 符号 | 必须用 realme 同源码树自编译 |
| realme GPL:`realme_gt-AndroidT-kernel-source`(5.4.147)+ `realme_gt-AndroidT-vendor-source`(techpack + oplus 树) | github realme-kernel-opensource | 源码可用,落后设备 107 个子版本 |

## 二、源码组装要点(踩坑记录)

1. **GPL 发布树含 75 个悬空 symlink**(指向未发布的 `vendor/oplus/...`)——
   `vendor-src` 仓库正好就是缺的那棵树。`fix_dangling.py` 批量重定向到 vendor-src,
   5 个无处指向的 stub 兜底。`oppo_project.h` 在 vendor-src/vendor/oplus/kernel/system/include/。
2. **缺失 Kconfig 引用**(kernel/sched_assist 等)→ kfix.sh 收敛循环逐个 stub。
3. **scripts/gcc-wrapper.py**(高通警告包装器)会因任何警告报错 → 已直通化(neuter)。
4. 两处 OPPO 私有代码 strict-prototypes 真错误(-Werror)手工加 `void`。
5. **susfs 5.4 补丁 5 个 hunk reject**(OPPO 魔改 fs 核心):namespace.c 头部声明块、
   fd.c seq_show(OPPO 是 3 参数 printf 无 ino)、fdinfo.c(旧版 inotify API:
   mark->ignored_mask 而非 inotify_mark_user_mask)、task_mmu.c include、mount.h KABI——
   全部已手工落位(适配 OPPO 代码风格)。open.c 的 SUS_SU hunk 为弃用功能死代码,
   配置 n,不落位。
6. KSUN 官方 susfs 胶水补丁(10_enable_susfs_for_ksu)不适配 KSUN 分叉,跳过;
   KSUN 的手动钩子补丁(min_scope_syscall_hooks_v1.5)落位成功(仅 open.c 一处 reject,
   已手工)。
7. SUSFS 15 个符号补丁不含 Kconfig → fs/Kconfig 手工补声明块(见 integrate.sh)。
8. **KSU 版本钉死**(build20 起):容器 git 读不了挂载目录(safe.directory),浅克隆
   count=1 → KSU_VERSION=30001,而 manager 硬性要求 `MINIMAL_SUPPORTED_KERNEL=33188`
   (Natives.kt)。已 unshallow ksun-driver(dev 分支,3746 commits,tag v3.4.2),
   make 显式传 `KSU_GIT_VERSION_VALID=1 KSU_GIT_VERSION=3746 KSU_GIT_TAG=v3.4.2`
   → KSU_VERSION=33746 ✓。
9. **管理器签名已核对**(scripts/check_manager_sig.py,复刻内核 apk_sign.c 的 v2 块
   解析:外层 u64、内部字段全 u32):spoofed 管理器 APK 证书 998 字节,
   sha256 = 79e59011…21bf7,与 Kbuild 内置默认值**完全一致**(官方签名重打包),
   无需传 KSU_NEXT_MANAGER_SIZE/HASH 覆盖。
10. KSUN 5.4 API 兼容第 2 批(build20):policy/allowlist.c +supercall/supercall.c
    的 `task_work_add(.., TWA_RESUME)` → 5.4 签名是 bool,包一层
    `KSU_TWA_RESUME`(5.9 以下 = true);allowlist.c 补
    `#include <linux/sched/task.h>`(put_task_struct);policy/app_profile.c
    disable_seccomp 的 `seccomp.filter_count` 加 5.9 版本守卫(OPPO 树的
    struct seccomp 只有 mode/filter 两成员)。susfs/ 目录(LKM 胶水)不在
    Kbuild obj 列表,不参与编译,无需修。
11. runtime/ksud_integration.c + sulog/event.c(build22):
    `copy_{from,to}_user_nofault` → `probe_kernel_{read,write}`(<5.9 宏),
    `strncpy_from_user_nofault` → `strncpy_from_user`(同 sucompat.c 既有方案)。
12. **SELinux 引擎整体换血(build23,关键决策)**:dev 分支的 selinux 引擎
    按 5.10+ 布局写(`selinux_state.policy` / `struct selinux_policy` /
    `filename_trans_key` / policy_mutex),OPPO 5.4 是前 5.0 布局
    (state->ss->policydb + policy_rwlock,filename_trans 的 stype 内联在 key、
    datum 只有 otype、hashtab API 是 3 参数旧签名)。
    **解法:整组换成 KSUN `origin/legacy` 分支的 selinux 引擎**
    (ksun-patches/legacy-selinux/,自 4.9 起全版本守卫,连
    `#ifndef TWA_RESUME` 都有):
    - selinux/{rules.c, sepolicy.c, selinux.c, selinux.h, sepolicy.h} ← legacy
    - selinux/compat/kernel_compat.{c,h} ← legacy(Kbuild 加
      selinux/compat/kernel_compat.o)
    - 保留 dev 的 selinux/inode.c
    - 接口签名 dev/legacy 完全一致(handle_sepolicy/apply_kernelsu_rules/
      setup_selinux/is_init...),supercall 层无需改动
    - OPPO policydb 有 filename_trans_ttypes(5.0-5.6 字段)+ 旧式 key 结构,
      正好落在 legacy 的 <5.7 代码路径上,零适配
13. legacy 引擎的落位收尾(build24-26):
    - legacy Kbuild 靠 grep 树文件自动定义兼容宏,换宿主后要手工补:
      `-DKSU_COMPAT_HAS_CURRENT_SID`(OPPO objsec.h 已带 current_sid)、
      `-DKSU_COMPAT_USE_SELINUX_STATE`(5.4 有 selinux_state/ss)
    - legacy selinux.h 补 dev 侧原型:ksu_selinux_inode(_init)、
      ksu_selinux_superblock(_init)(dev 的 file_wrapper.c/selinux_hide.c 在用)
    - sulog/event.c:<5.9 无 linux/minmax.h → kernel.h(min/max 都在)
    - drivers/power/oplus/v1/oplus_debug_info.c 两处 implicit-int
      (`static ui_to_soc_jump_flag = false;`/`static flag = false;` → bool)

## 二·五、2026-11-29 21:00 首次刷机失败复盘(BOOTLOOP)

### 现象
- `fastboot boot new-boot-susfs.img` 返回 OKAY 但设备仍以 stock 5.4.254 启动
  (realme bootloader 对 `fastboot boot` 静默忽略,不报错)
- 直接 `fastboot flash boot_b` 后:开机 → 反复重启 → A/B 重试计数耗尽 →
  bootloader 自动切槽回落 → 设备最终正常(回落后先以 stock 启动)
- 回落后 /sys/fs/pstore 为空(OPPO 未配置 ramoops),无法取得 panic 日志

### 根因(已确认,非补丁错误)
| 项 | 我们编译的 | 设备实际 |
|---|---|---|
| 源码树 | realme_gt-**AndroidT** (GPL) | 固件 **Android 14** (AndroidU) |
| kernel SUBLEVEL | **5.4.147** | **5.4.254** |
| Image 大小 | 37.9 MB | 49.2 MB |
| techpack(display/audio/camera) | 只有 stub | 真实驱动(msm_drm.ko 等) |

- CONFIG_MODVERSIONS=y 下 vendor 模块按符号 CRC 强校验;5.4.147 内核与
  5.4.254 固件的 378 个 vendor 模块 CRC 大面积不匹配 → 显示/音频/相机
  等关键驱动拒载 → 系统起不到 zygote → 启动中止 → A/B 重试 → 回落
- 另:AndroidT 树比固件落后 107 个子版本,跨一个大版本,不能用

### 教训
- **禁止**再从 AndroidT(5.4.147)树构建刷入本机
- realme `fastboot boot` 不可靠,验证只能靠真刷(有 A/B 回落兜底 + boot 备份)
- 刷机前必须做 CRC 预校验:用 stock 模块 __versions 对比编译产物

### 正确路线
- 官方源:`realme-kernel-opensource/realme_gt2-realme_gt-AndroidU-kernel-source`
  Makefile `SUBLEVEL = 254`,覆盖 RMX3310(GT2)与 realme_gt(RMX2202),
  同为 lahaina 平台 → `susfs-kernel-u/` 工作区
- 设备端实测:`RMX2202_14.0.0.1700(CN01)`,内核 `5.4.254-qgki-gd4cf24744491`
- U 源码树 dts/config 里无 RMX2202 专属目录(只有 lahaina 通用 config),
  device tree 会由 boot 镜像原有 dtb 承担(repack 保留原 dtb)
- U 树同样有 114 个符号链指向未发布的 vendor 树(techpack 也是 stub),
  需要复用 AndroidT vendor-source? 不行——版本不匹配;需要评估 U 树
  自身是否含足够驱动(它自带 drivers/soc/oplus 实码 321 个文件)

## 三、配置策略

- 基线 = **设备实跑 config(/proc/config.gz)**,非 lahaina-qgki_defconfig
- `CONFIG_KSU=y`(KSUN 驱动在 drivers/kernelsu)+ 手动钩子模式
- SUSFS 全家桶 = y(SUS_SU 除外,弃用)
- **保留 CONFIG_MODVERSIONS=y**(关键:无 modversions 的内核反而加载不了
  stock 模块——vermagic 字符串缺 "modversions" token 直接 ENOEXEC)
- LOCALVERSION 不动(反正 MODVERSIONS 内核忽略版本前缀)

## 四、构建产物 → boot

```
new boot = 新 Image(susfs+KSU 内核) + stock ramdisk(magiskboot cpio restore 去 Magisk) + 原 dtb
root 来源 = 内核内 KSU(ksud)+ KSUN Manager v3.4.2(spoofed 包名版)
```

## 五、模块迁移预判

| 模块 | KSU 下预期 |
|---|---|
| TS-OSS | ✅ daemon 型,root manager 无关;sepolicy.rule 由 ksud 应用 |
| NeoZygisk | ✅ README 明确支持 KSU/APatch 宿主 |
| PIFork | ✅ 纯 Zygisk 模块,经 NeoZygisk API |
| Shamiko | ⚠️ 读 Magisk DB 语义,KSU 下可能无效/冗余 → 首启建议禁用,susfs+NeoZygisk 自带隐藏顶上 |
| Magisk app | 迁移完成后卸载(boot 已无 magisk) |

## 六、风险与回滚

- `fastboot boot new-boot.img` 临时试跑(不写盘):卡死/异常 → 长按电源强启即回原 boot
- 永久刷入前:boot_b 备份已在(/sdcard/mzk-backup + 本 notes 上级目录外 magisk31-zygisk/notes/)
- 最坏情况:fastboot flash boot_b 备份镜像 = 完整回到 Magisk 栈
- CRC 赌输的症状:开机后 WiFi/BT/振动等个别功能失效(对应模块 CRC mismatch 拒载)→ dmesg 可见
  "disagrees about version of symbol" → 退回 Magisk 栈或补编 techpack 模块
