# AndroidU (5.4.254) 重建 — 第二次尝试

## 为什么换树
2026-11-29 首次刷机 BOOTLOOP,根因:用 AndroidT GPL 树(5.4.147)编译的 Image
与固件(Android 14 / 5.4.254)的 vendor 模块符号 CRC 全不匹配 → 关键驱动拒载
→ 启动失败 → A/B 重试耗尽自动回落。教训见 ../susfs-kernel/notes/build-log.md。

## 新工作区
- kernel-src  = realme_gt2-realme_gt-AndroidU-kernel-source (SUBLEVEL=254,
  commit a66849e "Synchronize code for realme RMX3310_14.0.0.800(CN01)")
- vendor-src  = realme_gt2_realme_gt-AndroidU-vendor-source (340M,含真 techpack
  display/audio/camera/video/dataipa + vendor/oplus/kernel 全树 + qcom devicetree)
- 断链修复:75 个重定向到 vendor-src,3 个 stub,残余 0
- 构建基线 = 设备 /proc/config.gz (config_device_5.4.254)

## 验证策略(CRC 预校验门禁,本次核心改进)
1. 先构建 **vanilla**(无 KSU/SUSFS)→ 得 Module.symvers
2. crc_check.py 对比 stock 模块(msm_drm.ko / qca_cld3_wlan.ko /
   adsp_loader_dlkm.ko)的 __versions CRC 需求
   - 全部 OK → 内核 ABI 与固件一致,可以进入 KSU+SUSFS 集成
   - 有 BAD/MISSING → 不刷机,继续修树
3. 集成 KSU+SUSFS 后再跑一次 CRC 门禁(确认补丁未破坏 ABI:
   task_struct/mount 的 ANDROID_KABI_USE 只是替换保留槽,布局不变)
4. 两步都 PASS 才重打包刷入

## 已知坑(与 T 树对照)
- 全树 96+63 处 strict-C(含 vendor-src 符号链接目标,kernel/sched_assist 等)
- 14 处尖括号相对 include 需按上下文区分: sched.h/fuse 的相对 include 可解析
  (经 -I arch/arm64/include),仅 qpnp-power-on.c 需引号化
- 损坏的 .cmd 增量缓存(sync 大文件中断导致)会引发 "unterminated" 错误 → 需清理
- scripts/gcc-wrapper.py 会禁止警告 → 已用 T 树中性化版本覆盖
- kernel/locking/rwsem.c `#include <../sched/sched.h>` → 引号相对路径
- kernel/sched/{core,fair}.c `#include <../special_opt/special_opt.h>` → 引号
- 96 处 strict-C(空参函数/implicit int)全树横扫修复
- walt/hid trace 编译单元需要 CFLAGS -I$(src)
- fs/proc/task_cpustats/task_sched_info.c 浮点字面量 1e6 → 1000000
- mm/kshrink_lruvecd.c 缺返回类型

## 构建轮次记录(2026-11-29 夜)
- 第1-7轮:逐步暴露并修复 U 树与 T 树差异问题(见上)
- 第8轮:清理被 kill 截断的 .cmd 缓存(net/ipv4 metrics/gre_offload、crypto/msm qce50、clk-rpmh)
- 第9轮:qpnp-power-on.c qcom_pmicwd.h 尖括号→引号;恢复一批误改的 include(批量替换有风险,
  sched.h/fuse 等的尖括号相对 include 实际可经 -I arch/arm64/include 解析)
- 第10轮:touchpanel Makefile 补 -I$(src)(touch_pen 子目录引用上级 touchpanel_common.h)
- 第11轮:irq-gic-v3.c `extern is_first_ipcc_msg` → `extern int`
- 第12轮:cnss2/bus.c bus_type 类型 enum→u32(同 T 树)
- 第13轮:netfilter case 冲突排查 —— 本树 xt_connmark.c/xt_mark.c 是 match+target
  合一文件(git 无大写版本),真正独立冲突只有 HL/RATEEST/TCPMSS 的 target;
  对应 config 已关(TARGET_HL/RATEEST/TCPMSS/DSCP=n,MATCH_HL/DSCP/TCPMSS=n)。
  uapi 头(xt_connmark.h/xt_mark.h/xt_rateest.h/xt_tcpmss.h/ipt_ecn.h/ipt_ttl.h/
  ip6t_hl.h)经 git hash 逐一比对,内容完好无损
- 第14-16轮:进 drivers/power 与 drivers/soc/oplus:
  - oplus_stm8s.c `static stm8s_parse_fw_from_array(...)` → 补 `int`
    (函数体尾部有 return 0,不能是 void)
  - oplus_subsys_sleep_monitor.c `#include <oplus_subsys_sleep_monitor.h>` → 引号
    (头文件就在同目录)
  - drivers/staging/android/ion/ion_buffer.c `inline is_allocator_svc(...)` →
    `static inline bool`(仅本文件使用)
- kheaders 重新生成耗时显著(gen_kheaders.sh 遍历 include),每轮重启后有 CHK 阶段
- 备注:全树静态扫 implicit-int 噪声过大(typedef 无法完整枚举,如 kuid_t/
  ide_startstop_t/NEON uint8x16_t),不如让增量编译逐轮暴露(单轮 1-2 分钟)
- 第17轮:drivers/tty/serial + drivers/soc/qcom 的本地 trace 头需要 `-I$(src)`
  (define_trace.h 产生 "./serial_trace.h" / "./hyp_core_ctl_trace.h" 相对包含);
  hung_task_enhance.c `<../include/theia_send_event.h>` → 引号;
  kernel_fb.c `__exit kernel_fb_exit()` → `(void)`
- 第18轮:oplus_sy6529.c `a == x | b == y` → 加括号/`||`;
  qcom_pmicwd.c `raise_wdt_issue` 无限循环无返回 → `static void`;
  qcom_enhance_watchdog.c `static oplus_print_utc_cnt = 0` → `static int`
- 第19轮:slabtrace.h 的 `kernel/msm-5.4/...` 相对包含(原 GPL 布局 project/
  kernel/msm-5.4)在现布局下失效 → 改 `"../../../../../../kernel-src/mm/*.h"`
  (6 层:文件实际位于 vendor-src/vendor/oplus/kernel/system/slabtrace);
  oplus_nu1619.c `x == 0 & y == 0` → `(x==0) && (y==0)`
- 第20轮:slabtrace.h `extern alloc_loc_track(...)` → `extern int`(同 T 树);
  theia/powerkey_monitor.c 两处 `char buf[const变量] = {0}`(GCC 视 const int
  为 VLA,禁止初始化)→ 改为数组 + memset(与 T 树同修法)
- 每轮单次约 1-4 分钟(增量),用 docker 容器 mzk-uX 跑 build_vanilla.sh

## stock 模块全集分析(CRC 门禁范围,2026-11-29 22:20)
- 设备 /vendor/lib/modules 共 378 个 .ko,**两套构建混放**:
  - 顶层 99 个:vermagic `5.4.254-qgki-gd4cf24744491`(与 /proc/version 完全一致),
    module_layout CRC = 0xdc7fd1bf → **这才是当前内核的模块集**
  - `5.4-gki/` 279 个:vermagic 无 `-qgki-`,module_layout = 0x1e5b7ab7
    → 另一种构建,设备当前内核不会加载(实测 only-gki 已加载模块 = 0)
- 顶层 99 个的符号需求:2098 个符号,945 个由其自身导出,CRC 一致性 OK
- 工具:
  - `stock_required.py stock-modules/all --flat` → stock_required.json +
    stock_exported.json(解析 __versions 与 __ksymtab_*)
  - `crc_gate.py Module.symvers` → 分类 OK/BAD/MODULE/MISSING,
    BAD=0 且 MISSING=0 才 PASS(退出码 0)
- 已知陷阱:integrate.sh 会 `cp config_device_5.4.254 .config`,该备份必须同步
  全部手工 config 改动(DSCP/TCPMSS/TEST_KIT 等),否则集成构建会退回到坏配置
- ksun-driver-adapted 内 .git 是拷错的无关仓库(3 commits)→ 必须 make 传
  KSU_GIT_VERSION_VALID=1 KSU_GIT_VERSION=3746 KSU_GIT_TAG=v3.4.2(见
  build_integrated.sh);陈旧 .o/.cmd 已清理

## 关键转向: 必须用 Clang + LTO + CFI 构建(2026-11-29 22:30)

### 证据链
1. GCC 构建到 vmlinux 后,`kernel/module.o` 的 `__crc_module_layout = 0x3e36746b`,
   而设备 stock 模块要求 `0xdc7fd1bf` → 任何 stock 模块都会在 check_version
   第一关(module_layout)被拒 → 必然 bootloop
2. 设备 /proc/config.gz(新鲜 dump,`config_device_fresh`)明确:
   - CONFIG_CC_IS_CLANG=y / CONFIG_LD_IS_LLD=y / CONFIG_CLANG_VERSION=110002
   - CONFIG_LTO_CLANG=y / CONFIG_CFI_CLANG=y / CONFIG_CFI_CLANG_SHADOW=y
   - CONFIG_SHADOW_CALL_STACK=y(+VMAP) / CONFIG_INIT_STACK_ALL_ZERO=y
3. stock 模块确实是 CFI 插桩的:msm_drm.ko 里有大量 `<fn>.cfi_jt` 符号,
   且 UNDEF 引用 `__cfi_slowpath`(CRC 0x2cd90edd,在 2098 个需求符号里)
4. `struct module` 带 `#ifdef CONFIG_CFI_CLANG` 字段 → GCC(无 CFI)编译出的
   struct module 与 stock 不一致 → module_layout CRC 必然不同
   (CFI 还会在 module.h 里加字段,SHADOW_CALL_STACK 影响 task_struct 等)

### 结论
- 用 GCC 构建的 Image 无论怎么修源码都不可能加载 stock 模块(CFI 运行时缺失 +
  struct 布局差异导致的 CRC 全面不符)
- 必须复刻设备构建条件: Clang 11 + LTO_CLANG + CFI_CLANG(_SHADOW) +
  SHADOW_CALL_STACK + INIT_STACK_ALL_ZERO,config 直接取设备 /proc/config.gz

### 工具链
- 容器镜像 `mzk-kbuild-c11`(Dockerfile.clang11): 基于 mzk-kbuild 加
  clang-11 / lld-11 / llvm-11 / libclang-common-11-dev(Ubuntu focal arm64 原生,
  比 Rosetta 跑 x86_64 快)
- 备用: `toolchain/clang-r383902b.tar.gz`(AOSP prebuilt,342MB,x86_64,
  对应设备版本串 "Android (6877366 based on r383902b1) clang version 11.0.2").
  若 CRC 门禁发现 clang 11.0.0 与 11.0.2 的预处理差异,可在 linux/amd64 容器
  (Rosetta)里用这个精确版本对照
- 配置 `config_device_clang` = 新鲜 /proc/config.gz + 4 处本地适配
  (DSCP/TCPMSS 三项关闭因 APFS 大小写冲突;CHG_TEST_KIT 关闭因 test-kit.h;
  SECTION_MISMATCH_WARN_ONLY=y 仅构建期)+ clang olddefconfig
  → 关键项全部保留: LTO_CLANG=y CFI_CLANG=y CFI_SHADOW=y SCC=y INIT_STACK_ZERO=y
- 构建脚本 `build_clang.sh`;GCC 产物已全部清除(不能混用)
- **踩坑(第一次 clang 构建白跑)**: 5.4 LTO 构建在 scripts/Makefile.build 里
  硬编码 `LLVM_NM := llvm-nm`(Makefile:797,无版本后缀)。Ubuntu 只提供
  `llvm-nm-11`,于是 `if $(LLVM_NM) $@ | grep -q __ksymtab` 全部失败 →
  **一个 .symversions 都没生成**(modversions CRC 全丢),且不报错、只是
  "version generation failed" 警告。修复:Dockerfile 里给 clang/clang++/
  ld.lld/llvm-ar/llvm-nm/llvm-objcopy/llvm-objdump/llvm-strip/llvm-as/
  llvm-dis/llvm-link/opt/llc 全部建无后缀软链到 /usr/local/bin,并在 make
  命令行显式传 LLVM_NM=llvm-nm-11 LLVM_AR=llvm-ar-11。
  验证方法:`find kernel-src -name "*.symversions" | wc -l` 应随构建增长
  (正常 1700+),内容形如 `__crc_xxx = 0x........;`
- LTO 全量链接(vmlinux.o)是单线程瓶颈:3152 个编译单元(约 8 分钟)之后,
  ld.lld 单进程 ~96% CPU、RSS 3.3GB、thinlto-cache 涨到 800MB+,
  耗时与内存都远超普通 GCC 构建 → 容器需 ≥4GB 可用内存

### 遗留风险
- 源码树是 RMX3310_14.0.0.800(2024-07 发布),设备内核构建于 2025-02-13
  (commit d4cf24744491,未公开)。即使工具链一致,跨 7 个月的安全补丁可能
  造成部分符号 CRC 不同 → 由 crc_gate.py 量化,再决定是否可接受/需找更近源码

## techpack 必须真实接入(2026-11-29 23:00)

### 现象
Clang 构建首次跑到 LTO 链接时 4 个未定义符号:
`msm_drm_register_client` / `msm_drm_unregister_client` /
`register_lcdinfo_notifier` / `unregister_lcdinfo_notifier`
(调用方:drivers/input/oplus_fp_drivers/anc_driver/jiiov_platform.c、
drivers/power/oplus/v1/oplus_charger.c、drivers/soc/oplus/sensor/oplus_ssc_interact)

### 定位过程
1. 设备 /proc/modules 有 `msm_drm`(2.8MB 模块),但 stock msm_drm.ko 的
   .symtab 里**没有**这 4 个符号 → 不是模块导出的
2. 真正的定义在 `vendor-src/kernel/msm-5.4/techpack/display/oplus/oplus_notify.c`
   和 `oplus_lcm_brightness_notify.c`,由 `CONFIG_DRM_OPLUS_NOTIFY=y` /
   `CONFIG_DRM_LCM_BRIGHTNESS_NOTIFY` 编成**内置**(obj-$(...) += xxx.o)
3. 我们树里 `techpack/` 只有 `stub/`(T 树遗留的空壳),techpack 真实目录
   根本没进编译 → 这 4 个符号缺失

### 坑:符号链接目录 find 不跟随
`techpack/Kbuild` 用
`techpack-dirs := $(shell find $(srctree)/techpack -maxdepth 1 -mindepth 1 -type d)`
枚举子目录。`find -type d` **不跟随符号链接**,所以
`ln -s ../../vendor-src/... techpack/display` 完全无效。
解法:真实拷贝(`cp -R`,techpack 共 46MB,可接受),不能用软链。

### 修复清单
1. `cp -R vendor-src/kernel/msm-5.4/techpack/{display,audio,camera,video,dataipa} kernel-src/techpack/`
2. 修复拷贝后 3 个断链(audio/soc/core.h、audio/soc/pinctrl-utils.h、
   audio/include/soc/internal.h → 分别指向 kernel-src/drivers/pinctrl/core.h、
   drivers/pinctrl/pinctrl-utils.h、drivers/base/regmap/internal.h)
3. `techpack/stub/stub.c` 保持空(T 树里的假符号必须清掉,否则与真实定义重复)
4. techpack/display/oplus/oplus_display_panel.c:491 `__exit ..._exit()` → `(void)`
5. 验证:`make techpack/` → 546 个 .o,0 错误;`oplus_notify.o` 正常生成

## 混入 GCC 旧产物导致 LTO 链接失败(2026-11-29 23:20)

### 现象
接入 techpack 后 LTO 链接报:
`relocation R_AARCH64_ABS32 cannot be used against symbol __crc_xxx; recompile with -fPIC`
涉及 `__crc_create_process_reclaim_enable_proc` / `__crc_register_mtrack_debugger` /
`__crc_kevent_send_to_user` / `__crc_oplus_memory_dump` /
`__crc_create_swappiness_para_proc` / `__crc_unregister_mtrack_*`

### 根因
`make clean` 在本树会因 `Documentation/Kbuild: Is a directory` 直接中断
(Makefile:1963 _clean_Documentation),**实际没清任何东西**。
结果 2065 个 GCC 编译的 .o(如 mm/mm_osvelte/sys-memstat.o、lowmem-dbg.o)
与新编译的 1484 个 clang .o 混在一起。GCC 的 modversions 用绝对地址重定位
(`__crc_* = 0x...` 写进 .o),clang 的 LTO 链接器无法接受 → 报 -fPIC 错误。
这些符号与 stock 模块需求无关,纯粹是构建卫生问题。

### 正确清理方式(不要用 make clean,也不要删 usr/include)
```bash
find . \( -name "*.o" -o -name "*.a" -o -name ".*.cmd" -o -name "*.symversions" \
        -o -name "*.mod" -o -name "*.mod.c" -o -name ".*.d" \
        -o -name "*.symtypes" -o -name "*.symref" \) -type f -delete
rm -rf .thinlto-cache .tmp_* vmlinux vmlinux.o System.map Module.symvers \
       arch/arm64/boot/Image
```
**不要** `rm -rf usr/include`:里面有 git 跟踪的 `Makefile`/`.gitignore`,
删了会报 `No rule to make target 'usr/include/Makefile'`;
若已误删:`git checkout HEAD -- usr/include`
验证:`find . -name "*.o" -type f | wc -l` 应为 0。
教训:**GCC 与 Clang 构建绝不能共用 objtree**,切换工具链必须彻底清空。

### 二次踩坑: find 不跟随符号链接(2026-11-29 23:30)
第一次"彻底清理"后仍报同样的 `__crc_*` 绝对重定位错误,因为:
- `mm/mm_osvelte`、`drivers/soc/oplus/*`、`drivers/input/touchscreen/*` 等
  都是**指向 vendor-src 的符号链接目录**
- `find .` 默认**不进入符号链接目录** → 那些目录里的 GCC 旧 .o 全部幸存
  (实测 955 个)
- 于是 genksyms 没跑(旧 .o 的 .cmd 已删,但 .o 本身被 make 当成最新),
  `sys-memstat.symversions` 为空 → Module.symvers 里
  `unregister_mtrack_procfs` 等 CRC = **0x00000000**
  → LTO 链接时报 `R_AARCH64_ABS32 cannot be used against symbol __crc_xxx`

### 终极清理命令(必须带 -L)
```bash
find -L . \( -name "*.o" -o -name "*.a" -o -name ".*.cmd" -o -name "*.symversions" \
        -o -name "*.mod" -o -name "*.mod.c" -o -name ".*.d" \
        -o -name "*.symtypes" -o -name "*.symref" \) -type f -delete
rm -rf .thinlto-cache .tmp_* vmlinux vmlinux.o System.map Module.symvers \
       arch/arm64/boot/Image
```
验证 `find -L . -name "*.o" -type f | wc -l` = 0。
**排查信号**:Module.symvers 里出现 `0x00000000` 的 CRC → 该符号 genksyms
没跑,一定是残留旧 .o。

## ✅ CRC 门禁通过(2026-11-29 23:35)—— 关键里程碑

### vanilla Clang+LTO+CFI 构建结果
| 项 | 值 |
|---|---|
| Image | 45.6 MB(设备 49.2 MB,量级吻合) |
| vmlinux | 571 MB |
| Module.symvers | 13824 个符号,零 CRC 为 0 |
| 编译单元 | 2941+,0 错误 |
| symversions | 1771 个文件正常生成 |

### CRC_GATE = PASS
```
stock required symbols: 2098
  OK      = 1607   (内核 CRC 与固件一致)
  MODULE  =  491   (由 stock 模块自身提供,不换)
  BAD     =    0
  MISSING =    0
```

### 关键符号逐一核对(全部 MATCH)
| 符号 | stock | ours |
|---|---|---|
| module_layout | 0xdc7fd1bf | 0xdc7fd1bf |
| __cfi_slowpath | 0x2cd90edd | 0x2cd90edd |
| printk | 0xc5850110 | 0xc5850110 |
| kmalloc_caches | 0xa11dedfa | 0xa11dedfa |
| dev_pm_opp_get_voltage | 0xaea13abb | 0xaea13abb |
| dev_pm_opp_find_freq_ceil | 0xc40d6ba3 | 0xc40d6ba3 |
| msm_drm_register_client | 0xe23f0fe3 | 0xe23f0fe3 |

### 意义
这证明:**用同一份 AndroidU GPL 源码树 + Clang 11 + LTO + CFI 构建,
产出的内核 ABI 与设备固件(2025-02 构建、commit 未公开)完全兼容**。
之前担心的"跨 7 个月安全补丁导致 CRC 漂移"没有发生 ——
说明这段时期 realme 未改动导出符号的签名(只改实现),或改动落在非导出路径。
→ 可以安全进入 KSU+SUSFS 集成阶段

## KSU+SUSFS 集成构建(第 3-5 轮)

### 第 3 轮失败:`ld.lld-11: error: undefined symbol: path_umount`
`drivers/kernelsu/feature/kernel_umount.c` 调用 `path_umount()`,
但该函数 **Linux 5.7 才进入 mainline**,5.4 树没有。

T 树(susfs-kernel)当时打过同样的 5.4 backport,位置
`susfs-kernel/kernel-src/fs/namespace.c:1876`。照搬到 U 树
`kernel-src/fs/namespace.c`(紧挨 `ksys_umount` 之前):

```c
/*
 * KSU 5.4 backport: path_umount() arrived in 5.7; feature/kernel_umount.c
 * needs it to unmount KSU paths from the current mnt namespace.
 */
int path_umount(struct path *path, int flags)
{
	struct mount *mnt = real_mount(path->mnt);
	int err;

	if (!may_mount())
		return -EPERM;

	if (path->dentry != path->mnt->mnt_root)
		return -EINVAL;

	err = do_umount(mnt, flags);

	/* we mustn't call path_put() as someone else is doing refcounting */
	return err;
}
```

### 其它 KSU extern 符号核查(全部有解)
| 符号 | 来源 |
|---|---|
| path_mount | 驱动自带 `selinux/compat/kernel_compat.c` 实现 |
| do_mount | fs/compat.c(内核) |
| avc_ss_reset | security/selinux/avc.c |
| ext4_unregister_sysfs | fs/ext4/super.c |
| __xa_alloc | lib/xarray.c |
| strncpy_from_user_nofault | 驱动 `#define` → `strncpy_from_user` |
| copy_from_user_nofault | 驱动 `#define` → `probe_kernel_read` |
| **path_umount** | **5.4 缺失 → 本次手动 backport** |

### 第 4 轮失败:`No rule to make target 'fs/namespace.c'`
假失败。宿主机正在编辑 `fs/namespace.c` 时 make 读目录,拿到不一致的
stat 结果。单独 `make fs/namespace.o` 立刻成功。重跑即过 ——
**不要在构建期间从宿主机改 kernel-src 里的源文件**。

### 第 5 轮失败:`fatal error: 'touchpanel_event_notify.h' file not found`
`make Image` 只编内建对象,`make modules` 才编到
`drivers/input/uff_fp_drivers/fp_driver.c`。该目录是软链:

```
kernel-src/drivers/input/uff_fp_drivers ->
  ../../../vendor-src/vendor/oplus/secure/biometrics/fingerprints/bsp/uff/driver
```

它自己的 Makefile 用 OPLUS 原始 monorepo 布局:
`$(srctree)/../../vendor/oplus/kernel/touchpanel/oplus_touchscreen_v2/touchpanel_notify`

我们树里 vendor 源在 `susfs-kernel-u/vendor-src/vendor/...`,
所以 `$(srctree)/../../vendor` 不存在 → 头文件找不到。

**修法**:把 `vendor-src` 下 3 处 Makefile 的 `../vendor/` / `../../vendor/`
改成 `../vendor-src/vendor/`:
```
vendor-src/vendor/oplus/secure/biometrics/fingerprints/bsp/uff/driver/Makefile:25,62
vendor-src/vendor/oplus/secure/biometrics/fingerprints/bsp/drivers_kernel/component3.0/mtk/oplus_fp_common/Makefile:18
```

**教训**:`make Image` 通过 ≠ `make modules` 通过。门禁必须用
`make modules` 产出的 Module.symvers(它才包含树内模块的导出符号)。

### make modules 会触发一次完整 LTO relink
`include/generated/compile.h` 被 UPD 后,`vmlinux.o` 依赖失效 →
重新 `LTO vmlinux.o`(约 15-20 分钟)。这是预期行为,不是死循环。

## ✅ 集成构建成功 + CRC 门禁二次 PASS(2026-11-30 00:17)

### 集成构建产物
| 项 | vanilla | KSU+SUSFS |
|---|---|---|
| Image | 45,632,000 | **45,830,656** (+199 KB) |
| vmlinux | 571 MB | 576,757,552 |
| Module.symvers | 784,121 B | **852,958 B** |
| 符号数 | 13,824 | **14,683** |
| 树内 .ko | — | 102 个 |
| 错误 | 0 | 0 |

### CRC_GATE 第二次 = PASS
```
Module.symvers symbols: 14683
stock required symbols: 2098
  OK      = 2075
  MODULE  =   23
  BAD     =    0
  MISSING =    0
CRC_GATE=PASS
```
OK 从 1607 → 2075,因为树内 102 个模块现在也导出符号
(原 491 个 MODULE 里有 468 个被我们自己的模块覆盖,仅剩 23 个依赖 stock 模块)。

### 关键符号仍然逐一 MATCH
| 符号 | 值 |
|---|---|
| module_layout | 0xdc7fd1bf |
| __cfi_slowpath | 0x2cd90edd |
| printk | 0xc5850110 |
| kmalloc_caches | 0xa11dedfa |
| dev_pm_opp_get_voltage | 0xaea13abb |
| msm_drm_register_client | 0xe23f0fe3 |

→ **证明 KABI 复用没有破坏结构布局**。原因:`ANDROID_KABI_USE(n,_new)`
展开为 `union { _new; struct { android_kabi_reservedN; }; _Static_assert(尺寸/对齐) }`,
尺寸和对齐完全不变;且 genksyms 走 `__GENKSYMS__` 分支时直接展开成
`android_kabi_reservedN`,CRC 计算看到的名字也与 stock 一致。

### vermagic 兼容性验证(刷机前必查)
stock(99 个顶层模块,全部一致):
```
vermagic=5.4.254-qgki-gd4cf24744491 SMP preempt mod_unload modversions aarch64
```
我们(102 个模块,全部一致):
```
vermagic=5.4.254-qgki-ga66849e0710c-dirty SMP preempt mod_unload modversions aarch64
```
release 串不同(设备 d4cf24744491 vs 源码 a66849e)**不影响**:
`kernel/module.c:1370 same_magic()` 在 `has_crcs`(=CONFIG_MODVERSIONS)时
先 `strcspn(...," ")` 跳过第一个空格前的 release token,只比较后面的 flags。
我们 `CONFIG_SMP=y / CONFIG_PREEMPT=y / CONFIG_MODULE_UNLOAD=y / CONFIG_MODVERSIONS=y`
与 stock flags 逐字一致 → 通过。

## ❌ 首次刷入 boot_b → 设备不启动(2026-11-30 00:19)

### 现象
刷入 `new-boot.img`(KSU+SUSFS Image 45,830,656 B + stock ramdisk)后:
- `dd` 回读校验 md5 完全一致 → 写入无损
- `adb reboot` 后设备**完全不枚举 USB**(`system_profiler` Product ID 计数 = 0)
- 15 分钟未恢复 → 与上次 bootloop 同签名

### 已排除
| 检查项 | 结果 |
|---|---|
| CRC 门禁 | PASS(2075 OK / 0 BAD / 0 MISSING) |
| module_layout | 0xdc7fd1bf == stock |
| __cfi_slowpath | 0x2cd90edd == stock |
| vermagic flags | SMP preempt mod_unload modversions aarch64 全一致 |
| same_magic() 跳过 release token | 已读源码确认(kernel/module.c:1370) |
| Image arm64 header | magic 0x644d5241, flags 0xa, 4K pages ✓ |
| 配置漂移 | 仅 3 个 =n 选项 + clang 版本串,无实质差异 |
| MODULE_SIG | 双方都 not set |
| ramdisk | 0 个 magisk/ksu 痕迹,cpio test rc=0 |
| 写入完整性 | dd 回读 md5 == 源文件 md5 |

→ **不是模块拒载导致的**(那样会走到 userspace 才崩,USB 会枚举)。

### 待定位
崩溃发生在**内核早期**,USB gadget 起来之前。可能原因:
1. KSU/SUSFS 集成本身(legacy SELinux engine / kprobe / su_mount_ns)
2. 基础 Clang+LTO+CFI 构建就不可启动(从未验证过 vanilla)
3. 设备 firmware 对 kernel 有额外校验(如 boot 分区 AVB / dm-verity)

### 下一步:二分
先刷 **vanilla Image**(45,632,000 B, sha256 5f32deeb...):
- 能启动 → 问题在 KSU/SUSFS 集成
- 不能启动 → 问题在基础构建,需要看 pstore/ramoops 崩溃日志

备份齐备:
- `/sdcard/Download/boot_b_preflash.img`(201326592 B, md5 10cd1989...)
- `boot_b_preflash-magisk31.img`(主机侧同 sha256)

## ✅✅ 二分成功:vanilla 能启动,KSU/SUSFS 集成是 bootloop 根因(2026-11-30 00:43)

### 决定性实验结果
刷入 **vanilla Image**(45,632,000 B, sha256 5f32deeb...,无 KSU 无 SUSFS):

```
$ uname -r
5.4.254-qgki-ga66849e0710c-dirty
$ cat /proc/version
Linux version 5.4.254-qgki-ga66849e0710c-dirty (root@637294a52430)
(Ubuntu clang version 11.0.0-2~ubuntu20.04.1, LLD 11.0.0) #6 SMP PREEMPT
$ getprop sys.boot_completed
1
$ lsmod | wc -l
62
```

**启动完全成功**,62 个 stock 模块正常加载。

### 结论
| 假设 | 结论 |
|---|---|
| 基础 Clang11+LTO+CFI 构建有问题 | ❌ **否定** —— 能启动,模块正常 |
| CRC 门禁结果不可信 | ❌ **否定** —— CRC 确实匹配,模块确实能载入 |
| vermagic release 串差异致命 | ❌ **否定** —— same_magic 确实跳过 release |
| 配置漂移导致 | ❌ **否定** —— 只差 3 个 =n 选项 |
| **KSU/SUSFS 集成导致** | ✅ **确认** |

→ CRC 门禁、工具链、config 全部是对的。问题精确落在
`integrate_u.sh` 引入的改动上(KSU 驱动 / susfs 补丁 / 两处 KABI 复用)。

### 下一步:在 KSU/SUSFS 内部继续二分
嫌疑排序(按"能在早期 300ms 内 panic"的可能性):
1. **`fs/namespace.c` 手工 hunk** —— 我手工加了 path_umount backport
   + 3 组 susfs extern/bool,且这里改的是 mount 路径,早期就会用到
2. **`include/linux/sched.h` / `mount.h` 的 ANDROID_KABI_USE** —— 结构体布局
3. **`fs/open.c` faccessat hook** —— 早期 init 就会调 access()
4. **susfs.c 的 sus_mount / try_umount 逻辑**
5. KSU 驱动本体(syscall patch / SELinux)

验证手段:每次只改一处,刷入,看能否启动。vanilla 已证明基线 OK,
所以任何 bootloop 都能立刻归因到当次改动。

## 定位过程:namespace.c 手工 hunk 与上游逐字一致(2026-11-30 01:00)

逐字对比 `susfs-patch/kernel_patches/50_add_susfs_in_kernel-5.4.patch`
与我手工补进 `kernel-src/fs/namespace.c` 的内容:

| 位置 | 结论 |
|---|---|
| `#include <linux/susfs_def.h>` 条件块 | ✅ 一致 |
| `susfs_is_current_ksu_domain/zygote` extern + 2 个 DEFINE_IDA + 2 个 BIT | ✅ 一致 |
| AUTO_ADD_SUS_KSU_DEFAULT_MOUNT / BIND_MOUNT / TRY_UMOUNT extern+bool 三组 | ✅ 一致 |
| `susfs_mnt_alloc_id` / `mnt_free_id` / `mnt_alloc_group_id` / `mnt_release_group_id` | ✅ 一致 |
| `alloc_vfsmnt` 加参 + `bypass_orig_flow` | ✅ 一致 |
| `vfs_create_mount` 两处 | ✅ 一致 |
| `clone_mnt` 大段 | ✅ 一致 |
| `do_loopback` 的 `orig_flow` | ✅ 一致 |
| `do_mount` dput_out 的 MAGIC_MOUNT 块 | ✅ 一致 |
| `copy_mnt_ns` 的 `CL_COPY_MNT_NS` / zygote 重排 | ✅ 一致 |
| `move_mount` out_from | ✅ 一致 |
| `path_umount` backport | 上游没有,是我为 5.4 新增的(T 树同款) |

→ **不是补丁错位**。namespace.c 的内容与上游完全一致。

### 但发现真正的早期崩溃路径
`init/main.c:797 vfs_caches_init()` → `init_mount_tree()` →
`vfs_kern_mount()` → `vfs_create_mount()`,全部发生在 **`start_kernel()` 内**,
远早于任何 initcall、远早于 ramoops 注册(设备在 ~0.33s 才注册 ramoops)。

而 `vfs_create_mount()` 里被 susfs 插入了:
```c
if (unlikely(susfs_is_current_ksu_domain())) { ... }
...
if (susfs_is_current_zygote_domain()) { ... }
```
两者都走到 `is_sid_match(cred, ...)` → `selinux_cred(cred)`
→ `cred->security + selinux_blob_sizes.lbs_cred`。

**此时 `current->cred` 是 `init_cred`,而 `init_cred.security` 是 NULL**
(`kernel/cred.c:41` 的初始化里没有 `.security` 字段,
只有 `lsm_early_cred()` 之后由 `security_prepare_creds` 之类填充)。

→ NULL + offset 解引用 → 早期 panic → ramoops 还没注册 → 无任何日志 →
bootloader 认为启动失败 → 重试 → 最终切 fastboot。**与全部现象吻合。**

### 因此 KSU-only 构建(关闭全部 14 个 SUSFS 选项)
SUSFS 关闭后,`vfs_create_mount` / `clone_mnt` / `copy_mnt_ns` / `do_loopback`
里所有 susfs 钩子都被 `#ifdef` 编掉 → 早期 mount 路径恢复纯净。
- KSU-only 能启动 → 确认是 SUSFS 的 mount 钩子
- KSU-only 也不启动 → 问题在 KSU 驱动本体

## 🔍 已确认的 CFI 级 bug:KSU 直接改写 sys_call_table(2026-11-30 01:10)

### 证据链

1. 本内核 **CONFIG_CFI_CLANG=y**,`System.map` 里有 **39,476 个 `.cfi_jt` 符号**:
```
ffffffc0100a2670 t __arm64_sys_read.cfi_jt     <- 局部符号,跳板
ffffffc0105b466c T __arm64_sys_read            <- 真正函数
ffffffc0104a7e3c T __cfi_slowpath
ffffffc01026e000 T __cfi_check
```

2. 直接读 `vmlinux` 的 `sys_call_table`(`.rodata`,0xffffffc0123e8998)
   实际内容 —— 存的是 **`.cfi_jt` 跳板地址,不是函数本体**:
```
sys_call_table[63] (read  ) -> 0xffffffc0100a2670   = __arm64_sys_read.cfi_jt
sys_call_table[64] (write ) -> 0xffffffc0100a27c8   = __arm64_sys_write.cfi_jt
sys_call_table[56] (openat) -> 0xffffffc0100a25b0   = __arm64_sys_openat.cfi_jt
```
这是 CFI 的**强制约定**:间接调用必须经过带类型哈希的跳板。

3. KSU 驱动却把**裸函数指针**写进去:
```c
// ksun-driver-adapted/runtime/ksud_integration.c:670
ksu_syscall_table_hook(__NR_read, ksu_sys_read, &orig_sys_read);
ksu_syscall_table_hook(__NR_fstat, ksu_sys_fstat, &orig_sys_fstat);

// hook/arm64/syscall_hook.c:39  patch_syscall_table()
ksu_patch_text(&ksu_syscall_table[nr], &fn, sizeof(fn), KSU_PATCH_TEXT_FLUSH_DCACHE);
```
`ksu_sys_read` / `ksu_sys_fstat` 都**没有** `__nocfi` 标注(对比同文件
`ksu_syscall_dispatcher` 是 `static long __nocfi`,说明作者知道这个坑)。

4. 后果:内核从 `sys_call_table` 取到裸地址后经 CFI 间接调用 →
   `__cfi_slowpath` 校验类型哈希 → 不匹配 → `panic()`。
   `CONFIG_CFI_CLANG_SHADOW=y`,所以是 shadow 校验失败 → 直接 panic。

### 为什么是"早期"崩(无 pstore)
`ksu_ksud_init()` 在 `kernelsu_init()`(device_initcall,initcall6)里被调用,
而 `ramoops_init` 是 **postcore_initcall(initcall2)** —— 理论上 ramoops 更早。
但 sys_call_table 一被污染,**任何一次 read/fstat 系统调用**都会立刻 panic;
`start_kernel` 末尾的 `kernel_init` 一跑 userspace 就中招。
此时 console/ramoops 还没把 oops 落盘完 → 设备复位 → 看起来"无日志"。

### 修复方向
1. 给 `ksu_sys_read` / `ksu_sys_fstat` 加 `__nocfi`(最小改动)
2. 或者:不碰 sys_call_table,改用 kprobe(驱动里已有 kprobe 基建)
3. 或者:写 `.cfi_jt` 跳板地址而非裸函数

注意:即便修好这两处,`ksu_syscall_dispatcher` 也是裸指针写进表里
(虽然函数本身 `__nocfi`,但表项类型仍是 `syscall_fn_t`,CFI 调用点
对表项的期望是 `.cfi_jt`)。**所以更彻底的方案是不用 sys_call_table 改写。**

## 🔍 OPPO secureguard 已排查(不是根因)(2026-11-30 01:20)

本内核带 OPPO 自家 root 防护,且**在系统调用热路径上**:

`arch/arm64/kernel/syscall.c:120`
```c
#ifdef CONFIG_OPLUS_KERNEL_SECURE_GUARD
	oplus_invoke_syscall(regs, scno, sc_nr, syscall_table);   // <- 替换标准 invoke_syscall
#endif
```

`oplus_invoke_syscall()` 会做:
```c
if ((IntUid_1st != 0) && (is_unlocked() == 0)) {
    if (uid 变小 || euid 变小 || fsuid 变小 || get_fs() > KERNEL_ADDR_LIMIT)
        oplus_root_reboot();      // 实际是 do_group_exit(SIGKILL)
}
```

**但 `is_unlocked()` 为真**(设备 `verifiedbootstate=orange`):
```c
bool is_unlocked(void) { return BOOT_STATE__ORANGE == g_boot_state; }
```
→ 整段防护被短路,**不是 bootloop 根因**。同理
`oplus_mount_block` / `oplus_exec_block` 都带 `!is_unlocked()` 门禁,全部失效。

### 但发现真正的双重 hook 问题
`CONFIG_KSU_KPROBES_HOOK` **未定义**,于是:
1. `fs/exec.c` 的 `SYSCALL_DEFINE3(execve)` 里直接调 `ksu_handle_execve_sucompat()`
2. 同时 `syscall_hook_manager.c` 又注册 `ksu_register_syscall_hook(__NR_execve, ...)`
   → 走 `sys_call_table` 的裸指针 dispatcher

**两条路径同时生效 = 重复处理 + CFI 违规**。

## 🎯 根因定案:CFI 强制 + KSU 改写 sys_call_table(2026-11-30 01:30)

### 决定性证据
`kernel/cfi.c`:
```c
#ifdef CONFIG_CFI_PERMISSIVE
#define cfi_failure_handler  __ubsan_handle_cfi_check_fail
#else /* enforcing */
#define cfi_failure_handler  __ubsan_handle_cfi_check_fail_abort
#endif

static inline void handle_cfi_failure(void *ptr) {
	if (IS_ENABLED(CONFIG_CFI_PERMISSIVE))
		WARN_RATELIMIT(1, "CFI failure (target: %pS):\n", ptr);
	else
		panic("CFI failure (target: %pS)\n", ptr);     // <- 我们走这条
}
```
我们 `.config`:`CONFIG_CFI_CLANG=y`、`CONFIG_CFI_CLANG_SHADOW=y`、
**`# CONFIG_CFI_PERMISSIVE is not set`** → **CFI 违规 = panic,不是警告**。

### 完整的失败链
1. 本内核 syscall 入口不是标准 `invoke_syscall()`,而是
   `arch/arm64/kernel/syscall.c:120` 的 `oplus_invoke_syscall()`
   (因 `CONFIG_OPLUS_KERNEL_SECURE_GUARD=y`,设备也是 y)。
2. `oplus_hook_syscall.c:66` 做间接调用:
   ```c
   syscall_fn_t syscall_fn = syscall_table[array_index_nospec(scno, sc_nr)];
   ret = __oplus_invoke_syscall(regs, syscall_fn);   // -> syscall_fn(regs)
   ```
3. 我们内核的 `sys_call_table` 里存的是 **`.cfi_jt` 跳板**
   (直接从 vmlinux 读出来的,见上一节:`read -> 0xffffffc0100a2670`
   = `__arm64_sys_read.cfi_jt`)。
4. KSU 驱动 `runtime/ksud_integration.c:670-671` 却写入**裸函数指针**:
   ```c
   ksu_syscall_table_hook(__NR_read,  ksu_sys_read,  &orig_sys_read);
   ksu_syscall_table_hook(__NR_fstat, ksu_sys_fstat, &orig_sys_fstat);
   ```
   `ksu_sys_read` / `ksu_sys_fstat` **没有 `__nocfi`**
   (同文件 `ksu_syscall_dispatcher` 有,说明作者清楚这个坑,只是漏了这两个)。
5. 第一次 `read()`/`fstat()` → 表项是裸地址 → 间接调用点做 CFI 类型哈希校验
   → 不匹配 → `handle_cfi_failure()` → **`panic("CFI failure")`**。
6. panic 发生在 userspace 刚起来时(`kernel_init` 跑 init),
   ramoops/console 还没把 oops 落盘 → 复位 → bootloader 重试 →
   多次失败后切 fastboot。**完美解释"无日志 + 无限重启"**。

### 为什么 vanilla 能启动
vanilla 没有 `CONFIG_KSU`,这些 hook 全部编掉 → `sys_call_table`
保持纯净的 `.cfi_jt` 跳板 → 一切正常(实测 62 个模块加载)。

### 修复方案(按推荐度)
**方案 A(最干净):不碰 sys_call_table,全走 kprobe**
- 驱动里已有完整 kprobe 基建(`input_event_kp`、`susfs_kprobe.h`)
- 定义 `CONFIG_KSU_KPROBES_HOOK` 让 `fs/exec.c` 等处的直接 hook 编掉
- `ksud_integration.c` 的 `ksu_sys_read`/`ksu_sys_fstat` 改成 kprobe

**方案 B(最小改动):给两个函数加 `__nocfi`**
```c
static long __nocfi ksu_sys_read(const struct pt_regs *regs)
static long __nocfi ksu_sys_fstat(const struct pt_regs *regs)
```
但要注意:表项被替换成裸指针后,`__cfi_slowpath` 校验的是
**调用点期望的类型哈希 vs 目标函数的哈希**。`__nocfi` 只是让目标函数
不生成校验桩,调用点仍然会校验 → **可能仍然 panic**。
所以方案 B 不保险。

**方案 C(最稳):patch 到 `.cfi_jt` 跳板**
把 `ksu_syscall_table_hook` 写入的值改成 `ksu_resolve_symbol_for_functable_hook()`
解析出的 `.cfi_jt` 地址(驱动里已有这个函数)。

### ⚠️ 修正:上面的 CFI 推断有一个漏洞
`syscall_fn_t` 是 `long (*)(const struct pt_regs *)`,
`ksu_sys_read` / `ksu_sys_fstat` 签名**完全相同**:
```c
typedef long (*syscall_fn_t)(const struct pt_regs *regs);
static long ksu_sys_read(const struct pt_regs *regs);
static long ksu_sys_fstat(const struct pt_regs *regs);
```
CFI 校验的是**类型哈希**(函数签名),不是"是否 .cfi_jt 跳板"。
签名相同 → 类型哈希相同 → **裸指针也能通过 CFI 校验**。

所以"写入裸指针导致 CFI panic"这个推论**不成立**。
`.cfi_jt` 是编译器为间接调用自动生成的跳板,但 CFI 的判定依据是
`__cfi_check` 里的类型哈希,而非指针落在哪个符号上。

→ 需要等 KSU-only 构建的**实测结果**来定位,不能只靠静态推断。
   这正是为什么要跑二分:vanilla 已证明基线 OK,
   KSU-only 就能判定问题在 KSU 本体还是 SUSFS。

### ⚠️ 第二个修正:ramoops 其实比 KSU 更早注册
```
fs/pstore/ram.c:1268        postcore_initcall(ramoops_init);   // level 2
drivers/kernelsu/core/init.c:259  module_init(kernelsu_init);   // -> device_initcall, level 6
```
level 2 早于 level 6,所以 **ramoops 在 KSU 之前就已就绪**。
那"崩太早所以没日志"的说法不成立 —— 如果 KSU 在 initcall 里 panic,
ramoops 应该能抓到。

除非:
- panic 发生在 ramoops 注册之前 → 只有 `mnt_init()`(core_initcall 之前的
  `vfs_caches_init()` 阶段)那一类早期路径才符合
- 或者 panic 太猛烈(如二次异常、栈溢出)导致 pstore 没写下去

`mnt_init()` 是 `__init` 函数,在 `start_kernel()` 里直接调用,
**早于所有 initcall**,此时 ramoops 尚未注册。
而 SUSFS 的 `susfs_is_current_ksu_domain()` 恰好被插进
`vfs_create_mount()`,正是 `mnt_init() -> init_mount_tree() -> vfs_kern_mount()`
这条链上 —— **这个组合才解释得通"零日志"**。

→ SUSFS 的 mount hook 仍是第一嫌疑,且与"无 pstore"现象自洽。

---

# BOOTLOOP 根因定位(2026-11-30 凌晨)

## 决定性二分

| 内核 | 结果 |
|------|------|
| vanilla(无 KSU/SUSFS) | ✅ 完美启动,62 stock 模块加载 |
| KSU-only(14 个 SUSFS 全关) | ❌ 同样挂死,USB 完全不枚举 |
| KSU+SUSFS 集成 | ❌ 挂死 |

→ **元凶在 KSU 驱动本身,与 SUSFS 挂载 hook 无关。**

## 静态排除的假设(都错了)

1. **CFI 冲突** — 反汇编 `oplus_invoke_syscall`(0xffffffc01030cd4c)确认它确实做
   跳转表成员检查(`cmp x8,#0x1ff; b.hs` 失败分支),KSU 写入的裸函数地址
   (0xffffffc0111cf0e0)不在 `.cfi_jt` 表 [0xffffffc0100a242c, +0x800) 内。
   **但失败分支只是 `bl __cfi_slowpath` 然后 `b ...+0x74` 继续 `blr x24`**,
   而 OPPO 把 `__cfi_check_fail` 改成了空函数(`kernel/cfi.c`)。
   → CFI 非致命,排除。
2. **CRC/vermagic/config 漂移** — KSU-only 构建 CRC_GATE=PASS
   (2075 OK / 23 MODULE / 0 BAD / 0 MISSING);config 与 vanilla 的差异
   **只有** 4 行 KSU 开关。
3. **susfs mount hook 在 mnt_init() 早期 panic** — KSU-only 同样挂死,推翻。
4. **RANDSTRUCT 破坏 security_hook_heads 遍历** — `# CONFIG_RANDSTRUCT` 未启用。

## 真正的根因:ABI 签名错位(严重)

`fs/exec.c` 用**旧版 KSU 的 5 参数签名**声明并调用了 `ksu_handle_execve_sucompat`:

```c
extern int ksu_handle_execve_sucompat(int *fd, const char __user **filename_user,
                                      void *__never_use_argv, void *__never_use_envp,
                                      int *__never_use_flags);
ksu_handle_execve_sucompat((int *)AT_FDCWD, &filename, NULL, NULL, NULL);
```

但 KSUN v3.4.2 的实现(`feature/sucompat.h`)是 **3 参数**:

```c
long ksu_handle_execve_sucompat(const char __user **filename_user,
                                int orig_nr, struct pt_regs *regs);
```

C 链接不做类型检查 → 编译/链接全通过,运行时参数整体错位:

| 位置 | 调用方传入 | 被调方解读 |
|------|-----------|-----------|
| 1 | `(int*)AT_FDCWD` = -100 | `filename_user` |
| 2 | `&filename` | `orig_nr` |
| 3 | `NULL` | `regs` ← **NULL** |

`ksu_handle_execve_sucompat_common()` 第一件事就是 `PT_REGS_PARM2(regs)`
→ **空指针解引用 → panic**。

而 `execve` 是 **init(PID 1)启动的第一个关键 syscall**,
`ksu_su_compat_enabled` 默认 `true`(sucompat.c:37),无任何开关保护。
→ 内核在能打印任何日志之前就死了,所以 pstore 里什么都没有。

## 修复

`fs/exec.c` 里 `SYSCALL_DEFINE3(execve)` 和 `COMPAT_SYSCALL_DEFINE3(execve)`
的 hook 全部移除(KSUN 已通过 syscall dispatcher 的 `ksu_hook_execve`
+ sys_enter tracepoint 处理 execve,这处 in-tree hook 本就冗余)。

## 其余 in-tree hook 签名核查(全部安全)

| 文件 | hook | 签名 | 状态 |
|------|------|------|------|
| fs/open.c | `ksu_handle_faccessat` | 4 参一致,glue no-op | ✅ |
| fs/read_write.c | `ksu_handle_sys_read` | 3 参一致,且被 `ksu_vfs_read_hook`(默认 false)保护 | ✅ |
| fs/stat.c | `ksu_handle_stat` | 3 参一致,glue no-op | ✅ |
| drivers/input/input.c | `ksu_handle_input_handle_event` | 3 参一致,且 `ksu_input_hook` 从未置 true | ✅ |
| **fs/exec.c** | `ksu_handle_execve_sucompat` | **5 参 vs 3 参** | ❌ **已修** |

## 教训

**交叉核对每个 `extern` 声明与它真正链接到的实现签名。**
C 的分离编译 + 无类型链接会让 ABI 错位完全静默地通过编译和链接,
只在运行时炸,而且炸在最早期的 syscall 上时连日志都留不下。

---

# 第二轮分析(2026-11-30 02:30) — 用户反馈"还是不断重启"

## 首要事实:修复版从未被刷入

| 镜像 | 构建时间 | 内容 | 是否刷过 |
|------|---------|------|---------|
| `boot-ksuonly.img` | 01:17 打包(01:05 构建) | KSU-only, execve **未修** | ✅ 刷过(导致挂死) |
| `Image-fix-nopanic-45.8MB` | 02:09 构建 | KSU+SUSFS, execve **已修** | ❌ **从未刷入** |
| `kernel-src/arch/arm64/boot/Image` | 02:20 构建 | KSU+SUSFS, execve 已修 + PANIC_TIMEOUT=5 | ❌ **从未刷入** |

所有挂死实验用的都是 01:05 的**修复前**镜像。修复后的验证结论(见下)只在
反汇编层面做过,没有经过实机验证。

## CFI 假设:用机器码彻底排除

`oplus_invoke_syscall`(0xffffffc01030cd4c)的跳转表检查:

```
adrp x8, 0xffffffc0100a2000 ; add x8,x8,#0x42c   -> 表基址 0xffffffc0100a242c
sub  x8, x24, x8
ror  x8, x8, #0x2
cmp  x8, #0x1ff
b.hs 0xffffffc01030ceac                          -> slowpath
blr  x24
...
0xffffffc01030ceac: bl __cfi_slowpath
0xffffffc01030cec4: b  +0x74  -> 回到 blr x24    <- 注意: 照样执行!
```

`__cfi_slowpath` -> `find_cfi_check` -> `__cfi_check` -> 类型不匹配 ->
`bl __cfi_check_fail`。而 `__cfi_check_fail`(0xffffffc0104a7fe0)的机器码是:

```
ffffffc0104a7fe0 <__cfi_check_fail>:
ffffffc0104a7fe0: d65f03c0      ret
```

**一条 ret,空函数**(OPPO 把它从 `handle_cfi_failure()` 改掉了,且
`CONFIG_QGKI=y` 连 `pr_err` 都不打)。

结论:**CFI 类型不匹配既不 panic 也不阻止执行**,彻底不是原因。

## execve 签名错位:证据链完整

来源 `ksun-patches/syscall_hook/min_scope_syscall_hooks_v1.5.patch`(为旧版 KSU 写的):

```c
extern int ksu_handle_execve_sucompat(int *fd, const char __user **filename_user,
                                      void *__never_use_argv, void *__never_use_envp,
                                      int *__never_use_flags);
ksu_handle_execve_sucompat((int *)AT_FDCWD, &filename, NULL, NULL, NULL);
```

KSUN v3.4.2 实现(`feature/sucompat.h`):

```c
long ksu_handle_execve_sucompat(const char __user **filename_user,
                                int orig_nr, struct pt_regs *regs);
```

参数错位后 `regs = NULL`,而 `PT_REGS_PARM2(x)` 展开为
`((struct pt_regs *)x)->regs[1]` → 读地址 0x8 → page fault →
`CONFIG_PANIC_ON_OOPS=y` → panic。

`CONFIG_KSU_KPROBES_HOOK` 未定义(已核实),所以这段 hook 确实被编译进去了。

## 为什么没有 panic 日志(重要疑点,尚未完全解释)

PID 1 第一次执行 `/init` 走的是 `run_init_process()` → `do_execve()`,
**直接调内核函数,不经过 sys_call_table**,所以不会触发这个 hook。
真正的触发点是 init 主程序自己 `execve("/system/bin/init", ["init","selinux_setup"])`,
那时 ramoops 早已注册(postcore_initcall),console 区本应有内容。

实测 pstore 全空。可能原因(待验证):
1. OPPO 的 init.oplus.debug.rc 在下次启动时会 copy 并清空 console-ramoops-0;
   若之后又发生过一次 panic/重启,旧内容被覆盖。
2. panic 发生在 `console_flush_on_panic()` 之前(例如 fault 处理路径里再次 fault)。
3. 该设备的 ramoops console 区被 OPPO 的 dumpinfo/rsv0x 分区机制挤占。

## 全量签名审计结果

用脚本比对 in-tree 所有 `extern ksu_*/susfs_*` 声明 vs 驱动实现:

| 函数 | 声明参数数 | 实现参数数 | 状态 |
|------|-----------|-----------|------|
| ksu_handle_faccessat | 4 | 4 | OK |
| ksu_handle_stat | 3 | 3 | OK |
| ksu_handle_sys_read | 3 | 3 | OK |
| ksu_handle_input_handle_event | 3 | 3 | OK |
| ksu_try_umount | 4 | 4 | OK |
| susfs_is_current_ksu_domain | 1 | 1 | OK |
| susfs_is_current_zygote_domain | 1 | 1 | OK |
| susfs_try_umount_all | 1 | 1 | OK |
| **ksu_handle_execve_sucompat** | **5** | **3** | **已修** |
| ksu_handle_execveat_sucompat | 5(SUS_SU 下) | 3 | 潜伏(已注释) |
| ksu_handle_devpts | 1(SUS_SU 下) | **不存在** | 潜伏(已注释) |

SUSFS 侧(susfs_auto_add_*, susfs_spoof_uname, susfs_sus_ino_* 等)全部签名一致。

**结论:execve 是唯一的致命签名错位,已修复。**

## 修复后验证(仅静态)

修复后的 `__arm64_sys_execve`(0xffffffc0105c1d48)反汇编:

```
bl getname_flags
mov w0, #-0x64          ; AT_FDCWD
bl __do_execve_file
ret
```

只调用 `getname_flags` 和 `__do_execve_file`,**无任何 KSU 调用**。
`__arm64_compat_sys_execve` 同样干净。
`ksu_handle_execve_sucompat.cfi_jt` 符号消失(证明没有直接调用点)。

CRC_GATE=PASS(2075 OK / 23 MODULE / 0 BAD / 0 MISSING)。

## 待办

- 修复版尚未经过实机验证。
- 若刷入后仍重启,下一个嫌疑是 `ksu_preinit_init()` 的 init 劫持
  (`preinit=0` 可关闭),以及 `ksu_syscall_table[42]` 安装裸 dispatcher 地址
  是否会被 OPPO 的 `oplus_invoke_syscall` 以别的方式影响。

---

# 最终根因(2026-11-30 22:30) — 二分法定位

## 二分实验全过程

| 实验 | 配置 | 结果 |
|------|------|------|
| vanilla | 无 KSU/SUSFS | ✅ 启动 |
| KSU-only | KSU, 无 SUSFS | ❌ 崩溃 |
| 修复 execve hook | + execve ABI 修复 | ❌ 仍崩溃 |
| preinit=0 | cmdline 关闭 preinit | ❌ 仍崩溃 |
| B1 | 禁用 ksud_init 的 read/fstat hook | ❌ 仍崩溃 |
| **B2** | **禁用所有 feature + 所有 builtin hooks** | **✅ 启动成功** |
| **B3** | 恢复 A 组(9 个通用 feature) | **✅ 启动成功** |
| **B4** | 只恢复 ksu_syscall_hook_manager_init() | **❌ 崩溃** |

→ 根因锁定在 `ksu_syscall_hook_manager_init()`。

## 真正的根因:phys_from_virt 在 5.4 上无法处理块映射

B2/B3 的 dmesg 暴露了决定性线索:

```
KernelSU: sys_call_table=0xffffffee4cbe8898
KernelSU: patch syscall 42, 0xffffffee4a8a25ec -> 0xffffffee4a8a25f8
KernelSU: failed to patch kernel address 0xffffffee4cbe89e8: -2
KernelSU: patch syscall 42 failed
KernelSU: dispatcher installed at slot 42        ← 仍然报告"成功"!
```

`-2` = `-ENOENT`,来自 `phys_from_virt()`。

### 为什么失败

这个内核是 **`CONFIG_PGTABLE_LEVELS=3`**(39 位 VA,3 级页表)。

`phys_from_virt()` 的 pmd 层:

```c
pmd = pmd_offset(pud, addr);
#if defined(pmd_leaf)            // ← 5.4 arm64 根本没有 pmd_leaf!
    if (pmd_leaf(*pmd)) return __pmd_to_phys(*pmd) + (addr & ~PMD_MASK);
#endif
if (pmd_none(*pmd) || pmd_bad(*pmd))
    goto fail;
```

而 5.4 arm64 的 `pmd_bad()` 是:

```c
#define pmd_bad(pmd)  (!(pmd_val(pmd) & PMD_TABLE_BIT))
```

关键常量(`arch/arm64/include/asm/pgtable-hwdef.h`):

```
PMD_TYPE_TABLE = 3 << 0
PMD_TYPE_SECT  = 1 << 0     ← 2MB 块映射
PMD_TABLE_BIT  = 1 << 1
```

**块映射(PMD_TYPE_SECT)的 `PMD_TABLE_BIT` 位是 0**,所以
`pmd_bad(块映射) = !(val & 2) = 1` → **被判为 bad → goto fail → -ENOENT**。

而 `sys_call_table` 在 `rodata`(`0xffffffc0123e81d8`,介于
`__start_rodata` 和 `__end_rodata` 之间),内核用 **2MB 块映射** 建立,
正好命中这个缺陷。

### 完整崩溃链

1. `ksu_syscall_hook_init()`:
   - `ksu_syscall_table_hook(42, ksu_syscall_dispatcher)`
   - → `ksu_patch_text()` → `phys_from_virt()` → **-ENOENT**
   - → `sys_call_table[42]` **仍是 `__arm64_sys_ni_syscall`**
   - → 但 `ksu_dispatcher_nr` 已被设为 42
   - → `ksu_syscall_table_hook()` **忽略返回值**,还打印 "dispatcher installed"
2. `ksu_syscall_hook_manager_init()`:
   - `ksu_register_syscall_hook(__NR_execve, ksu_hook_execve)` → `syscall_hooks[221]` 非空
   - `register_trace_prio_sys_enter()` → `syscall_regfunc()` 给所有线程设
     `TIF_SYSCALL_TRACEPOINT`
3. PID 1 执行 `execve("/system/bin/init", ["init","selinux_setup"])`:
   - `el0_svc_common` → `syscall_trace_enter` → `trace_sys_enter`
   - → `ksu_sys_enter_handler`: `ksu_has_syscall_hook(221)` 为真
   - → `regs->syscallno = ksu_dispatcher_nr = 42`
   - → 返回 42
   - → `oplus_invoke_syscall(regs, 42, ...)` → `sys_call_table[42]` = ni_syscall
   - → **返回 -ENOSYS**
   - → init 无法 exec selinux_setup → **系统起不来 → 重启循环**

这也解释了为什么 pstore 里没有可读日志:内核本身没 panic,
是 userspace 的 init 反复失败导致的启动失败/重启。

## 修复(4 处)

### 1. phys_from_virt:补上块映射处理(核心修复)

`drivers/kernelsu/hook/arm64/patch_memory.c`:

```c
pmd = pmd_offset(pud, addr);
#if defined(pmd_leaf)
    if (pmd_leaf(*pmd))
        return __pmd_to_phys(*pmd) + (addr & ~PMD_MASK);
#else
    /* 5.4 arm64 没有 pmd_leaf(),而 pmd_bad() 会把块映射判成 bad */
    if (!pmd_none(*pmd) && pmd_sect(*pmd))
        return __pmd_to_phys(*pmd) + (addr & ~PMD_MASK);
#endif
```

pud 层同样补了 `pud_sect()`(3 级页表下恒 false,为 4 级构建留的保险)。

### 2. ksu_syscall_table_hook:patch 失败时回滚

`drivers/kernelsu/hook/arm64/syscall_hook.c`:patch 失败时不再登记该槽,
并打印错误,避免"表项没改但 dispatcher_nr 已设"的静默不一致。

### 3. fs/exec.c:移除 5 参调 3 参的 execve hook

见上一节。KSUN 已由 dispatcher 的 `ksu_hook_execve` 处理。

### 4. SUS_SU 相关两处潜伏问题加注释

`do_execveat_common()` 与 `devpts_get_priv()` 里的 5 参/不存在的符号,
SUS_SU 未启用故不编译,已标注清楚。

## 教训

**从上游移植代码时,必须核对目标内核版本是否真有它依赖的辅助宏。**
`pmd_leaf()` 是 5.8+ 才统一引入的;5.4 用 `pmd_sect()`。
`#if defined(pmd_leaf)` 这种"优雅降级"写法在缺少 else 分支时,
会静默退化成错误行为,而不是编译报错。

第二点:**错误必须传播**。`ksu_syscall_table_hook()` 吞掉
`patch_syscall_table()` 的返回值,把致命失败变成一行日志,
再配合 tracepoint 的无条件重定向,就把一个可恢复的失败变成了死循环。

---

# 刷入验证结果(2026-11-30 23:10)

## ✅ 成功:内核启动 + KSU 完整工作

最终镜像 `boot-final-v5.img`(md5 `1dc4009e...`),内核 `5.4.254-qgki-ga66849e0710c-dirty #22`。

### 决定性证据:dispatcher 安装成功

修复前(崩溃):
```
KernelSU: patch syscall 42, 0x...25ec -> 0x...25f8
KernelSU: failed to patch kernel address 0x...89e8: -2     ← 失败
KernelSU: patch syscall 42 failed
```

修复后(正常):
```
KernelSU: patch syscall 42, 0xffffffe376aa25f0 -> 0xffffffe376aa25fc
KernelSU: dispatcher installed at slot 42                  ← 成功,无 -2
KernelSU: patch syscall 63, 0x...2670 -> 0x...26e4         ← read hook
KernelSU: patch syscall 80, 0x...2b0c -> 0x...2c24         ← fstat hook
KernelSU: patch syscall 63, 0x...26e4 -> 0x...2670         ← 后续正常还原
KernelSU: patch syscall 80, 0x...2c24 -> 0x...2b0c
```

### 功能验收

| 项 | 状态 |
|---|---|
| 系统启动 | ✅ `sys.boot_completed=1`,uptime 持续增长 |
| 内核版本 | ✅ `5.4.254-qgki-ga66849e0710c-dirty` |
| ksud | ✅ `ksud 3.4.2 (uapi: 5)` |
| KSU 模块管理 | ✅ 识别 5 个模块(含 Magisk 遗留) |
| rc hook 注入 | ✅ `read init.rc, rc_count: 355` → `append static 355` |
| ksud 执行 | ✅ `ksu fd installed` × 4 |
| second stage | ✅ `exec zygote, /data prepared, second_stage: 1` |
| post-fs-data | ✅ `on_post_fs_data!` |
| feature handler | ✅ su_compat / kernel_umount / sulog / adb_root / selinux_hide 全部注册 |
| CRC 门禁 | ✅ PASS(2075 OK / 23 MODULE / 0 BAD / 0 MISSING) |

### SUSFS 状态

SUSFS 的**内核侧 hook 全部就位**(编译进 `fs/*.c`):

| hook 点 | 处数 |
|---|---|
| `fs/namespace.c` → `vfs_create_mount` 等 | 6 |
| `fs/stat.c` → `susfs_sus_ino_for_generic_fillattr` | 2 |
| `fs/readdir.c` → `susfs_sus_ino_for_filldir64` | 5 |
| `kernel/sys.c` → `susfs_spoof_uname` | 2 |
| `fs/proc/task_mmu.c` → `susfs_sus_ino_for_show_map_vma` | 1 |

`fs/susfs.c` 提供完整 API:`susfs_add_sus_path` / `susfs_add_sus_mount` /
`susfs_add_sus_kstat` / `susfs_add_try_umount` / `susfs_set_uname` / `susfs_set_log` 等。

**但用户态接口缺失**:`ksud susfs support` 返回
`SUSFS operation not supported, please enable it in kernel`,
因为 `ksud` 发的是 supercall `0x555e1` / `0x555e2`,
而 `drivers/kernelsu/supercall/dispatch.c` 里**没有任何处理 SUSFS 命令的代码**。

→ SUSFS 的 kernel hook 在,但无法从用户态配置(不能加隐藏路径/挂载/uname spoof)。
这是移植层面的未完成项,不影响启动和 KSU 基础功能。

### SUSFS 无日志的原因(非故障)

`CONFIG_KSU_SUSFS_ENABLE_LOG` 未设置,`SUSFS_LOGI` 展开为空宏。
`fs/susfs.c:28-32`:

```c
#ifdef CONFIG_KSU_SUSFS_ENABLE_LOG
#define SUSFS_LOGI(fmt, ...) if (susfs_is_log_enabled) pr_info(...)
#else
#define SUSFS_LOGI(fmt, ...)          ← 空
#endif
```

### susfs_init 的 LTO 问题(已修)

`kernelsu_init()` 里调 `susfs_init()` 的代码被 thin LTO 优化掉了 ——
因为 `susfs_init()` 只 memset 两个静态变量 + 一条被禁用的日志,
优化器认为无副作用。`init.o` 里有 `U susfs_init` 引用,但最终 vmlinux
里没有对应的 `bl` 指令。

修复:改成在 `fs/susfs.c` 里用 `late_initcall(susfs_register_initcall)` 注册,
反汇编确认逻辑被内联进 `susfs_register_initcall`:

```
ffffffc01272e248 <susfs_register_initcall...>:
  str  wzr, [x8, #0x718]     ← susfs_spin_lock 清零
  str  wzr, [x9, #0x720]     ← susfs_uname_spin_lock 清零
  bl   memset                ← susfs_my_uname_init()
  mov  w0, wzr
  ret
```

## 构建配置漂移事故(已修复)

中途为了强制重编 `init.o`,手工跑了不带 `KSU_GIT_VERSION` 的 make,
触发了 `olddefconfig`,把 `CONFIG_LTO` / `CONFIG_LTO_CLANG` /
`CONFIG_CFI_CLANG` / `CONFIG_CFI_CLANG_SHADOW` 全部关掉
(变成 `CONFIG_LTO_NONE=y`),导致:

- Image 从 45,830,656 缩到 41,308,672
- CRC_GATE 从 PASS 变 FAIL(`__cfi_slowpath` 都 MISSING)
- `kernelsu_init` 地址从 `0xffffffc01276a8a0` 漂到 `0xffffffc012315c40`

修复:从 `config_integrated_backup` 恢复,重新加 `CONFIG_PANIC_TIMEOUT=5`。

**教训:任何 `make` 调用都必须带完整变量集,否则 `olddefconfig` 会静默
丢弃 `make ... Image` 不直接需要、但 ABI 必需的选项(LTO/CFI)。**

## 产物清单

| 文件 | 说明 |
|---|---|
| `boot-final-v5.img` | ✅ 当前设备上运行的最终镜像 |
| `boot_b_preflash-magisk31.img` | Magisk 31.0 原始镜像(回滚用) |
| `boot-final-working.img` | 上一个可用版本(无 susfs_init) |
| `boot-b1-noread.img` / `boot-b2.img` / `boot-b3.img` / `boot-b4.img` | 二分实验镜像 |
| `kernel-src/arch/arm64/boot/Image` | 最终内核(md5 `b62a9d6e...`) |

---

## SUSFS 用户态接口打通(2026-11-30 23:50)

### 根因(已用 ksud 二进制 + 源码双重确认)
设备上的 ksud 是 **KernelSU-Next 3.4.2**(`ksud 3.4.2 (uapi: 5)`),它查询 SUSFS 用 reboot(2) ABI:
```
syscall(SYS_reboot, 0xDEADBEEF, 0xFAFAFAFA, cmd, &payload)
  cmd = 0x555e1 (version) / 0x555e2 (features) / 0x555e3 (variant)
  payload.err 预置 126 (ERR_CMD_NOT_SUPPORTED)
```
内核必须回写 payload.err,否则 ksud 打印 `SUSFS operation not supported, please enable it in kernel`。

证据:
- ksud 二进制反汇编 `0x51e240 movz w3,#0x555e1`、`0x535d44 movz w3,#0x555e2`、`0x51e404 movz w1,#0x555e3`
- ksud 内嵌 `_susfs_guard_lkm.ko`(按 KMI 分类:android12-5.10 起),**没有 5.4 的 KMI** → `ksud susfs load` 在本机必然失败(`Failed to detect kernel KMI`)
- 本内核 `supercall.c` 的 `reboot_handler_pre()` 只认 KSU 自己的 magic2(0xCAFEBABE / 10006 / 10010 / 10011 / 10012),**不认 0xFAFAFAFA** → 命令落到真 reboot,payload.err 保持 126

### 关键事实:两套 SUSFS 实现
1. `fs/susfs.c`(builtin,编进 vmlinux):`CONFIG_KSU_SUSFS=y` + 13 个子选项全开,hook 全在,但**没有用户态命令入口**
2. `drivers/kernelsu/susfs/`(LKM 源码):有完整的 reboot(2) ABI 实现(susfs_supercall.c/policy/phys),但 **不在 Kbuild 里、没编 .ko、没加载**

路径选择:把 LKM 版的 ABI 派发逻辑,以 builtin 代码形式接进 `supercall.c` 的 reboot handler,对接 `fs/susfs.c` 的 API。

### ABI 陷阱(已本地验证)
ksud payload 结构体(与 LKM susfs_abi.h 一致):
- `st_susfs_version` size=20 err@16
- `st_susfs_variant` size=20 err@16
- `st_susfs_enabled_features` size=8196 err@8192

**与 builtin `include/linux/susfs.h` 的结构体完全不同**(builtin 的 `st_susfs_sus_path` 是 `{ino, path[256]}`,ksud 的是 `{path[256], err}`)。所以 add_sus_path 等配置命令**不能简单转发指针**,必须做字段转换——这是后续步骤。

### 第一步实现(本次):只读查询命令
新文件 `drivers/kernelsu/supercall/susfs_bridge.c` + `.h`:
- `ksu_susfs_bridge_is_supercall(magic1,magic2)`:识别 0xDEADBEEF/0xFAFAFAFA
- `ksu_susfs_bridge_handle(cmd,payload)`:处理 0x555e1/2/3,回写 version=`SUSFS_VERSION`(v1.5.5)、variant=`SUSFS_VARIANT`(GKI)、features=.config 里启用的 CONFIG_KSU_SUSFS_* 名字;其他命令返回 -ENOTTY 不动 payload
- `reboot_handler_pre()` 开头加分支:root 调用且 bridge 处理成功 → `regs->pc=regs->regs[30]; regs->regs[0]=0; return 1`(与 LKM kprobe 路径 152-154 行一致)
- `Kbuild` 加 `kernelsu-objs += supercall/susfs_bridge.o`
- `ksu_supercalls_init/exit` 加 bridge init/exit

**为什么先做查询命令**:只读、无 fs/susfs.c 调用、不 sleep,在 kprobe 上下文同步 copy_to_user 安全(现有 CHANGE_SPOOF_UNAME 分支已这么做)。先验证 reboot 通道打通,再加配置命令。

### 构建踩坑:双构建竞争
`docker start mzk-fixv5` 会自动跑 CMD(build_integrated_clang.sh),我又 `docker exec` 手动跑了一次 → 两个 ld.lld 同时写 vmlinux.o。已 stop 容器、清理 vmlinux/vmlinux.o/Image,重新单次构建。配置未漂移(LTO/CFI 全在,与 config_integrated_backup 零差异)。

### 回滚点
- 当前稳定 boot_b md5=`1dc4009e6e01fc561554181e92ac506f`(设备内备份 `/data/local/tmp/boot_b_stable.img`,主机 `boot-final-v5.img`)
- 槽位 _b,主机有 fastboot 可兜底

### ✅ SUSFS 用户态接口打通 — 刷入验证结果(2026-11-30 23:58)

**产物**:`Image-susfs-bridge` md5=`05f51d2eb7812a476c8be22e170f9127`;打包 boot `new-boot.img` md5=`d5eff7bb9115902417b26d06bda1b6e5`(设备 `/data/local/tmp/mzk_bridge_build/new-boot.img`);刷入 boot_b。

**验证(内核 #25,2026-11-30 15:50 编译)**:
```
ksud susfs support   -> Supported          (之前: operation not supported)
ksud susfs version   -> v1.5.5
ksud susfs variant   -> GKI
ksud susfs features  -> 13 个 CONFIG_KSU_SUSFS_* 全部列出
```
dmesg:
```
KernelSU: dispatcher installed at slot 42
SUSFS bridge: ready (builtin v1.5.5)     ← 新桥接初始化
KernelSU: reboot kprobe registered successfully
```
稳定性:uptime 39.70→44.75→91.37 单调递增,无 reboot/panic/oops。CRC_GATE=PASS(BAD=0/MISSING=0)。bridge 4 符号进 System.map,vmlinux 中 18 处引用,LTO 未优化掉。

**架构发现(重要)**:设备 root 实际来自 **Magisk**(`/product/bin/su -> magisk`,magiskd 运行,com.topjohnwu.magisk 安装,`/data/adb/modules/` 全是 Magisk 模块),**没有 KSU manager、没有 /data/adb/ksu/**。KSU 只是内核态运行,没有用户态 root grant 配套。SUSFS AUTO_ADD_ 隐藏的是 KSU/magic-mount 挂载,而暴露的 Magisk 挂载/su 需要另行处理。这是后续 root 隐藏方案的关键约束。

### KSU 用户态切换尝试(2026-12-01,失败已回滚)

**用户确认方向**:切换到 KSU 用户态(弃用 Magisk)。

**发现:KSU 用户态其实已在运行**:dmesg 显示内核 KSU rc hook 注入 `/data/adb/ksud post-fs-data|services|boot-completed`,以 `u:r:ksu:s0` 启动,ksud 拿到 ksu fd。`ksud debug info` = version 33746 / runtime_mode built-in / lkm false,与内核匹配。KSU manager app 已装(随机包名 `kqvdie.zeykvw.hpbcyd`,v3.4.2-spoofed,签名 hash `79e59011...` 与内核内置签名完全一致)。`/data/adb/ksu/bin/` 已释放 bootctl/busybox/resetprop。

**唯一矛盾**:`su` 命令被 Magisk 占据(`/product/bin/su -> magisk`)。KSU 的 su 未在 /data/adb/ksu/bin/su 释放(manager 未授权完成)。

**切换尝试(失败)**:从 boot_a(纯净 stock)提取 ramdisk + 我们的 KSU kernel,cmdline 设 `allow_shell=1`,刷入 boot_b。
- 结果:能开机(内核 #25),但 **shell 失去 root**(uid 2000),无 su 命令,无法访问 /data/adb。
- 根因:`allow_shell` 是 KSUN 的 module_param,但 builtin 内核不从 cmdline 读取(boot-patch 是通过 ramdisk 的 `ksu_config` 文件写入 `allow_shell=1 bundled=1`);纯净 ramdisk 缺 ksu_config → allow_shell 不生效 → 死锁(要授权需 root,要 root 需授权)。

**回滚**:fastboot flash boot_b boot-final-v5.img(#22),再刷回 bridge 镜像 `d5eff7bb...`(内核 #25 + Magisk root + SUSFS 查询可用)。当前状态:内核 #25,SUSFS Supported/v1.5.5,root=Magisk。镜像已存主机 `boot-bridge-magisk.img`。

**正确方案(未执行)**:用 `ksud boot-patch` 生成的完整 KSU ramdisk(带 ksu_config + KSU init wrapper + ksud),但:
1. 删除 ramdisk 里的 `kernelsu.ko`(5.10 LKM,与 5.4 builtin 内核不匹配)
2. 修改 `ksu_config` 把 `bundled=1` 改为 `bundled=0`(不加载 LKM)
3. 保留 `allow_shell=1` + KSU init wrapper(启动 ksud)
这样 KSU init 启动 ksud、allow_shell 生效、且不加载不匹配的 LKM。

**注意**:boot-patch 指定 `--kmi android12-5.10` 可绕过 KMI 检测(它只塞 LKM 文件,内核 builtin 会忽略)。

### KSU 用户态切换 — 多次尝试均失败,最终定论(2026-12-01)

**尝试记录**(均失败并已回滚):
1. 纯净 ramdisk(boot_a) + KSU kernel + cmdline `allow_shell=1` → shell 无 root
2. ksu_patched_boot(完整 KSU ramdisk) → shell 无 root
3. cmdline `kernelsu.allow_shell=1`(正确 module_param 名) → shell 无 root
4. 改内核 `allow_shell=true` 默认(重新编译,md5 ac9af3ef) + KSU ramdisk → shell 无 root

**根本障碍(定论)**:
- `ksud debug su` 即使从 root 环境调用也返回 `ksuctl failed: Operation not permitted`
- 内核 GRANT_ROOT ioctl 的 `allowed_for_su()` = `is_manager() || ksu_is_allow_uid_for_current(uid)`
- manager 判定依赖内核 manager appid 注册,而该注册只能由**已授权的 manager app 通过 reboot magic 设置**
- manager app(随机包名 kqvdie.zeykvw.hpbcyd,签名 hash 与内核内置一致)虽已安装,但无法在无 UI 交互的 adb 环境下完成首次授权
- KSU 二进制不含独立 `su` 命令(只有 ksud/busybox/bootctl/resetprop),KSUN 3.4.2 依赖 manager 授权 + su_compat

**这是 KSU 的安全设计:manager app UI 授权是信任根,自动化 adb 环境无法绕过。**

**最终状态**:回滚到 `boot-bridge-magisk.img`(md5 d5eff7bb,内核 #25 + Magisk root + SUSFS bridge)。SUSFS support=v1.5.5 可用。root 仍来自 Magisk。

**可行前进路径(需用户参与)**:
- 方案A:用户在设备图形界面打开 KSU manager app,手动完成首次授权/设置 manager,之后 shell 可获得 KSU root
- 方案B:保持当前 Magisk root,补 SUSFS 配置命令桥接(add_sus_path/mount/kstat/uname),用 Magisk 环境 + SUSFS 内核 hook 做隐藏(SUSFS hook 在内核态,对 Magisk 挂载也有效,只要能配置隐藏路径)
- 方案C:继续在内核态做 magic-mount 自动隐藏增强,绕开用户态授权

**代码改动现状**:
- `susfs_bridge.c/h`:SUSFS 查询命令桥接(已验证可用,保留)
- `core/init.c`:allow_shell 默认改为 true(已编译进 Image-allow-shell,但当前刷入的是 bridge 镜像不含此改动)

### ✅✅ KSU 用户态切换最终成功(2026-12-01 00:25)

**关键突破**:之前 5 次失败是因为 boot 镜像缺 `/system/bin/su`。成功的镜像是 `ksu_switch_v2/new-boot.img`(md5 be845b20),(1) 用 `ksu_patched_boot.img` 的完整 KSU ramdisk(含 init wrapper + ksu_config + ksud),(2) 换成 allow_shell=true 的新内核(md5 ac9af3ef,内核 #26)。KSU init wrapper 正确释放了 `/system/bin/su`。

**用户交互**:用户在设备上手动打开 KSU manager app 完成授权后,su 生效。

**验证结果(全部通过)**:
```
/system/bin/su -c id → uid=0 root context=u:r:ksu:s0    ← KSU 域,非 magisk
ksud --version → 3.4.2 (uapi: 5)
ksud debug info → version 33746 / runtime_mode built-in / lkm false
ksud susfs support → Supported
ksud susfs version → v1.5.5
ksud susfs features → 13 项全部列出
内核 #26 (allow_shell=true + SUSFS bridge)
magiskd 进程消失(Magisk 已彻底移除)
/data/adb/ksu/bin/ → bootctl/busybox/resetprop
shell 视角 /proc/mounts 无 ksu 挂载;/data/adb 拒绝访问
uptime 54.99→60.06 单调递增,ksu fd 正常分配
```

**最终产物**:`boot-ksu-final.img` md5=`be845b20d3366e75ad27010441da587e`(主机已存,设备 /data/local/tmp/ksu_switch_v2/new-boot.img)。当前 boot_b 即此镜像。

**代码状态**:
- `susfs_bridge.c/h`:SUSFS 查询命令桥接(已验证)
- `core/init.c`:allow_shell 默认 true(已编进 #26 内核)——这是让 KSU su 能自动提权的关键
- 新内核 `Image-allow-shell` md5=ac9af3ef(含 bridge + allow_shell)

**SPIC 检测(local nonce)**:Device Integrity=NO_INTEGRITY,App=UNEVALUATED。符合预期(TEE-broken 无法合法过 DEVICE;local nonce 不被 Google 信任)。google nonce 需配置 server URL。此项非本次 root 隐藏范围(用户明确 X 仅作检测效果)。

**回滚镜像**:`boot-bridge-magisk.img` md5=d5eff7bb(旧 bridge+Magisk)、`boot-final-v5.img` md5=1dc4009e(原始)。

### ✅ 启用管理工具:manager app 恢复可用(2026-12-01 00:50,内核 #27)

**问题**:manager app 首页显示 "不支持 | 未集成",副标题 "Non-GKI kernels are not supported. Integrate KernelSU-Next legacy driver in your kernel!",没有 Superuser 页面,无法管理模块。

**根因(两层,叠加)**:

1. **UAPI 版本不匹配**:内核驱动是 dev 分支 `uapi 6`,而设备上的 ksud / manager APK 是官方 3.4.2 正式版(编译期 uapi 5)。ksud 每次启动都执行 `ensure_uapi_version_matched()`,只要 kernel uapi != 5 就 `bail!("UAPI version mismatch ...")`,于是 `on_post_fs_data` / `on_boot_completed` 全部输出 `skip ...` 直接返回——dmesg 里从头到尾没有一条 `post-fs-data triggered` / `on_post_fs_data!` 日志,证实内核从未收到 boot 事件。
2. **内置 KSU 没有初始 manager crowning**:上游只在 late-load 路径和 pkg_observer 的 packages.list watcher 里做首次 `track_throne(false)`。本 5.4 树把 pkg_observer 裁掉了(`ksu_compat_glue.c` 把 `ksu_observer_init()` 变空桩,Kbuild 不编 `manager/pkg_observer.o`),而 builtin 启动路径又没有调用 `track_throne`(`on_boot_completed` 只 prune)。结果 `ksu_manager_appid` 永远是 `KSU_INVALID_APPID`;manager app 的 JNI `isManager()` 读 GET_INFO 的 `KSU_GET_INFO_FLAG_MANAGER`(bit 1) 为 0 → false;首页走进失败分支(那段 "Non-GKI" 文案只是非 GKI2 内核失败时的通用提示,与内核是否 GKI 无关)。

**修复(2 处核心改动)**:
- `include/uapi/supercall.h`:`KERNEL_SU_UAPI_VERSION` 6 → 5。uapi 6 相对 5 只是新增 `KSU_IOCTL_LOOKUP_SYMBOLS` 和 `KSU_GET_INFO_FLAG_PREINIT`,所有既有 ioctl 编号/结构体布局完全不变(纯增量),所以 uapi-5 用户态可完整工作。
- `runtime/boot_event.c`:
  - `on_post_fs_data()` 在 `ksu_load_allow_list()` 之后补 `track_throne(false)`(使用上一次启动留下的 `/data/system/packages.list`);
  - `on_boot_completed()` 的 `track_throne(true)` 改为 `track_throne(false)`(完整扫描 + 内部照常 prune,覆盖 post-fs-data 之后 PackageManager 重写 packages.list / 新装 manager 的情况)。

**产物**:Image md5=`69bf323c35fb343a62452f8d2a3c2be2`(内核 #27),boot 镜像 `boot-manager-uapi5.img` md5=`dd6fb01b4ac58162d72e3949bea82ac0`(当前 boot_b,ramdisk 沿用 KSU 版)。
**回滚**:`boot-ksu-final.img` md5=`be845b20`(内核 #26)+ `fastboot flash boot_b`。

**验证(全部通过)**:
```
dmesg: post-fs-data triggered → on_post_fs_data! → allowlist version: 4
       Searching manager... → Found manager .../kqvdie.../base.apk, is_manager: 1
       manager pkg: kqvdie.zeykvw.hpbcyd → Crowning manager: kqvdie.zeykvw.hpbcyd(uid=10295)
       boot_complete triggered → on_boot_completed!
ksud debug info → version 33746 / uapi_version 5 / runtime_mode built-in
manager 首页 → 工作中 | BUILT-IN (GKI1) | 版本 v3.4.2 (33746-5) | 超级用户 2 | 模块 5
              SuSFS 支持 | v1.5.5 (GKI) | Zygisk 注入 已启用(NeoZygisk v2.4)
Superuser 页 → Simple Play Integrity Checker(ROOT)、X(ROOT)、便签(UMOUNT)、抖音(UMOUNT)...
重启后 profile 仍在:ksud profile get com.twitter.android → stored:true, allow_su:true
```

**附带效果**:修复前 ksud 在 post-fs-data 直接返回,模块脚本其实从未在开机时执行;现在 PIF / NeoZygisk / TrickyStore / Systemless Hosts 等模块真正生效(NeoZygisk 已注入;Shamiko 仍显示 Unsupported environment,KSU 下不适用)。
**manager APK**:包名 `kqvdie.zeykvw.hpbcyd`,版本名 v3.4.2-spoofed;其 v2 签名证书 size/hash(`0x3e6` / `79e590...`)与内核 `EXPECTED_MANAGER_*` 完全一致(`ksud debug get-sign` 实测),所以 crowning 能通过签名校验。

### ✅ 处理 allow_shell 暴露面:shell_su_adb_only 默认开启(2026-12-01 01:05,内核 #29)

**先纠正一个事实**:KernelSU-Next 3.4.2 manager **没有交互式 su 请求弹窗**(APK 里只有 MainActivity / WebUIActivity,没有 SuRequest 组件;ksud 的 su 路径只是 `grant_root()` ioctl,被拒就报错)。所以把 `allow_shell` 彻底关掉会让 adb shell 永久失去 root,只能靠刷维护镜像恢复,会切断后续内核调试通道。

**采用的方案**:保留 `allow_shell=true`(维护通道),在内核里默认开启 `KSU_FEATURE_SHELL_SU_ADB_ONLY`(id 6):
- 规则:uid=2000 的进程只有在 **adbd 或 KSU root 进程是其祖先** 时才允许 su;
- 应用即使通过系统服务漏洞拿到 shell uid,也无法提权;
- 真实 `adb shell` 不受影响;
- `force_feature=...` 仍然优先;`ksud feature set` 运行时可改。

**代码改动**:
- `feature/shell_su_adb_only.c`:`ksu_shell_su_adb_only_init()` 注册 handler 后调用 `ksu_set_feature(KSU_FEATURE_SHELL_SU_ADB_ONLY, 1)` 作为默认值(forced 时自动跳过)。
- `core/init.c`:`allow_shell` 保持 true,注释改为说明"manager 无 su 请求弹窗,用 shell_su_adb_only 收口"。

**持久化坑**:`/data/adb/ksu/.feature_config` 里已有旧状态 `6=0`,会在 post-fs-data 覆盖内核默认值(dmesg 可见 1.97s set to 1 → 9.81s set to 0)。已执行 `ksud feature set shell_su_adb_only 1` + `ksud feature save`,现在配置里为 1,重启后保持。

**验证**:
```
dmesg: shell_su_adb_only: set to 1 (内核 init) → set to 1 (post-fs-data 加载配置)
adb shell su -c id → uid=0(root) context=u:r:ksu:s0          # 正常 adb 会话可用
reparent 到 init 的 shell-uid 进程 su → "inaccessible or not found" rc=127   # 被拒
对照:临时 feature set 0 → 同一进程 su → uid=0(root)          # 证明是 feature 生效
manager: 首页/超级用户/模块功能不受影响(内核 #27 的修复保持)
```

**产物**:Image md5=`8a62da54b38169b159367bf8a67bc54f`(内核 #29),boot 镜像 `boot-shellsu-adbonly.img` md5=`849d239622ad352ac2dca06a57d24e51`(当前 boot_b)。
**回滚**:`boot-manager-uapi5.img` md5=`dd6fb01b`(内核 #27)、`boot-ksu-final.img` md5=`be845b20`(内核 #26)。

**补充(01:08) — 两个副作用已处理**:
1. **manager 首次启动会把 CLI 授权的 profile 写回非 root**:00:50 第一次打开 Superuser 页面后,`/data/adb/ksu/.allowlist` 在 00:50:41 被重写为 `allow:0`(后续每次重启 load 都是 allow:0)。已用 `grant_root.sh` 重新授权 X / SPIC,并确认 `ksud profile get` = allow_su:true。注意 allowlist 持久化是 **异步的**(task_work 投递到 PID 1,通常几秒后 mtime 才更新),改完不要立刻重启。
2. **Shamiko 模块被删是它自己的遗留清理脚本干的**:logcat 显示首次 post-fs-data 执行了 `/data/adb/post-fs-data.d/.shamiko_cleanup.sh`,随后 ksud `remove module: /data/adb/modules/zygisk_shamiko` 并执行其 uninstall.sh;该脚本和 /data/adb/shamiko 均已自删。Shamiko 在 KSU 下本来就显示 "Unsupported environment",无功能损失;需要的话可重装,但仍不会工作。

**最终回归(重启后)**:
```
ksud feature get shell_su_adb_only → Value 1 / enabled
load_allow_uid: com.twitter.android allow: 1; SPIC 已重新授权 allow: 1
Crowning manager: kqvdie.zeykvw.hpbcyd(uid=10295)
adb shell su -c id → uid=0(root) context=u:r:ksu:s0
```
