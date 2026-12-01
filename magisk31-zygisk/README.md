# Magisk v31 + 独立 Zygisk 迁移方案

> ⚠️ **已弃用（2026-11-30）**：本方案已被自编译内核（KernelSU-Next + SUSFS）取代，
> 见 [../susfs-kernel-u/](../susfs-kernel-u/)。此处仅保留迁移记录作参考。
> `downloads/` 里的安装包和 boot 备份镜像已删除（可重新下载 / 已有等效备份在
> `susfs-kernel-u/boot_b_preflash-magisk31.img`）。

> **✅ 已于 2026-11-29 执行完毕**:迁移本身 100% 成功(Magisk 31.0 + NeoZygisk v2.4,
> Shamiko/PIFork/TS-OSS 兼容零回归),但 SPIC 判定仍为 NO —— 请求链路每一环
> (PIF 伪装/TS 伪造/DroidGuard CTF)经日志确认都在正常工作,拦截层收敛到
> 服务端 attestation 校验或设备标记。执行详情与证据:**[notes/migration-log.md](notes/migration-log.md)**。

> 目标:BASIC 层环境检测修复。当前设备连 `MEET_BASIC_INTEGRITY` 都拿不到,
> 说明 DroidGuard 客户端检测在拦截 —— Magisk **v30.7(2026-02 发布,注入特征已被
> 研究近 10 个月)+ 内置 Zygisk** 是最可能的暴露面。
>
> 本方案独立于 keybox/attestation 层(TrickyStoreOSS 那条线),只动 root 隐藏栈。
> 验收标准:**SPIC 稳定返回 BASIC 判定;TS-OSS 零回归;Shamiko 白名单语义保持。**

---

## 一、目录结构

```
magisk31-zygisk/
├── README.md                          ← 本方案
├── downloads/
│   ├── Magisk-v31.0.apk               ← 目标版本(保留 app hiding)
│   ├── Magisk-v31.1.apk               ← 备选(移除了 app hiding,见选型说明)
│   ├── NeoZygisk-v2.4-289-release.zip ← 首选替代
│   ├── ReZygisk-v1.0.0-release.zip    ← 备选 1
│   └── Zygisk-Next-1.5.3-880-22a1bf5-release.zip ← 备选 2(闭源)
├── scripts/
│   ├── precheck.sh                    ← 迁移前状态采集 + boot 备份(已执行)
│   └── verify.sh                      ← 迁移后验证
└── notes/                             ← 测试结果回填处
```

构件 sha256(下载于 2026-11-29,GitHub Releases,代理 127.0.0.1:10808):

| 文件 | sha256 |
|---|---|
| Magisk-v31.0.apk | `2c8a488b9a5293e578e95ae4f07e3c57aba4feec4a52ca4dd852a2692d6dd4e8` |
| Magisk-v31.1.apk | `89cefac0a318afa39fb3880c45c87b036c05bc1ebf02a7a715b7f8d7c26ac6e7` |
| NeoZygisk-v2.4-289-release.zip | `93a1425c67bb89f58a0dcb9fc823ec93f6472214f221e667a70b67c6a6e061a1` |
| ReZygisk-v1.0.0-release.zip | `7904649b8dcaf2b060c3432df4fee302aeb1258da199d2b425335e82d49510e6` |
| Zygisk-Next-1.5.3-880-22a1bf5-release.zip | `186a0a26c9fcb895af1954b42de831433c23d72d1bd0758b986069154359db67` |

## 二、选型结论

### 2.1 Magisk:v31.0(不是 31.1)

| 版本 | 发布 | 关键差异 |
|---|---|---|
| v31.0 | 2026-09-04 | Compose UI 重写;内置终端;**保留 app hiding(重打包+stub)**;Zygisk 支持 Android 17 |
| v31.1 | 2026-10-24(最新) | **移除 app hiding + stub + 反应式 su 提示**(改为 Superuser 页预授权);HSUM 支持;镜像补丁管线统一 |

**本机包名现状(precheck F 实测):`com.topjohnwu.magisk` 裸奔** —— 这是检测面。
v31.0 装好后应开启「隐藏 Magisk 应用」(随机包名 + stub)补上这个洞。

⚠️ **一旦开启 app hiding 就停在 v31.0**:v31.1 移除了 stub,隐藏后的 app 无法正常
升级/恢复。上 31.1 = 放弃 app hiding(topjohnwu 官方建议的替代是"卸载 Magisk app",
对需要 UI 的人不现实)。

### 2.2 Zygisk 替代:首选 NeoZygisk v2.4

| | NeoZygisk v2.4 | ReZygisk v1.0.0 | Zygisk Next v1.5.3 |
|---|---|---|---|
| 发布 | 2026-08-08(仓库活跃至 11-10) | 2026-05-10(仓库活跃至 11-21) | 2026-11-07 |
| 开源 | ✅(JingMatrix) | ✅ AGPL(PerformanC) | ❌ 全保留版权(v4-0.9.2 起) |
| 注入方式 | **ptrace 注入 zygote** | ZN fork,全 C 重写 | 原版独立实现 |
| 反检测特性 | **注入痕迹清理**(模块全部卸载后进程内零痕迹);**zygote 级直接 unmount**(实验性)+ setns 缓存干净命名空间兜底 | **自定义 linker**(CSOLoader/PLTI),不用系统 linker,防 linker 类检测 | 社区标准,成熟稳定 |
| Magisk 要求 | 关闭内置 Zygisk;**Enforce DenyList 保持 OFF**(官方明确警告与它的隐藏机制冲突) | 关闭内置 Zygisk;v1.0.0 换了 module id(装过旧版先删) | 关闭内置 Zygisk;Magisk ≥ 26402 |

**选 NeoZygisk 的理由**:反检测特性最直接对标 DroidGuard(痕迹清理 + zygote unmount
正是环境检测的探测点);开源可审计(与本工作台审计 TS 1.4.1 自校验的实践一致);
作者谱系可信(JingMatrix = TEESimulator 作者,我们已在跟踪其 issue 区)。

**降级路径**:NeoZygisk 与 Shamiko 冲突或不稳 → ReZygisk;仍不行 → Zygisk Next。

### 2.3 本机栈兼容性预判

| 组件 | 预期影响 |
|---|---|
| TrickyStoreOSS v3.1.0-201 | **零影响**——keystore2 daemon 注入,非 Zygisk 模块(仍需按 Stage 3 验证兜底) |
| Shamiko v1.2.5(whitelist ON) | Zygisk API 兼容层上应可用,但 **Shamiko × NeoZygisk 组合未广泛验证** → Stage 3 专项验证;失效则按回滚预案退化 |
| PIFork v19(**当前已启用**,注意主 README 17:07 快照写的"已禁用"已过时,以此为准) | Zygisk 模块,依赖 API 兼容层;迁移期间保持现状(一个变量都不加) |
| hosts v1.0 | 不相干 |

## 三、迁移前基线(precheck 实测 2026-11-29 17:53)

| 项 | 值 |
|---|---|
| 设备 | RMX2202,realme UI 14,UKQ1.230924.001,R.1cd4764-52389-1 |
| security_patch(真实) | 2025-03-01 |
| slot / BL | `_b` / 实际解锁(verifiedbootstate=green、flash.locked=1 是 PIFork resetprop 效果) |
| Magisk | 30.7 (30700),tmp `/debug_ramdisk` |
| settings | zygisk=1,denylist=0,bootloop=0 |
| 模块 | hosts 1.0 / playintegrityfix v19 / tricky_store v3.1.0(201)/ zygisk_shamiko v1.2.5(414)——全部无 disable |
| TS-OSS | daemon RUNNING,keystore2 注入标记 3,tee_status=FAILED -10003(结构性,已知) |
| target.txt | 6 个包全带 `!`(含 com.twitter.android) |
| **boot 备份** | `/sdcard/mzk-backup/boot_b-magisk30700-20261129-175306.img`(192MB) |
| 备份校验 | sha256 `a9256f73...dcb86706`,源/备份一致 ✅ |

## 四、迁移步骤(设备上操作)

### Stage 1:Magisk v31.0 升级(第一次重启)

```bash
adb push downloads/Magisk-v31.0.apk /sdcard/
```
1. 设备上安装 APK(覆盖安装,包名不变)
2. Magisk app → **安装** → **直接安装(推荐)** → 重启
3. 重启后快验:`adb shell su -c 'magisk -V'` 应输出 `31000`

### Stage 2:切换独立 Zygisk(第二次重启)

1. Magisk app → 设置 → **关闭 Zygisk**(两个替代品的硬性前提)
2. 顺手 → **隐藏 Magisk 应用**(仅 31.0 有;确认桌面图标变随机名)
3. 模块页 → 从存储安装 → `NeoZygisk-v2.4-289-release.zip` → **先看安装日志确认无错误,不要立即重启**
4. 重启

> 激进路径(合并 1/2 一次重启)理论可行,但"关 zygisk 开关"与"装替代模块"任一
> 步出错都直接 bootloop,不省这一次。

### Stage 3:验证

```bash
adb push scripts/verify.sh /data/local/tmp/mzk_verify.sh
adb shell su -c 'sh /data/local/tmp/mzk_verify.sh'
```

对照脚本内注释逐项检查 + 手动 checklist:
1. **SPIC → MEET_BASIC_INTEGRITY**(核心验收指标;不同时段多测,吃 A/B 桶)
2. 测前强刷缓存:`am force-stop com.google.android.gms com.android.vending; kill -9 $(pidof com.google.android.gms.unstable)`
3. root 检测 app(Momo/Ruru)对比迁移前,确认 Shamiko 白名单语义未丢
4. TS-OSS 零回归(verify.sh F 节)
5. X app 登录实测(本层通了也只是 BASIC;X 要 STRONG,attestation 层另说)

### Stage 4:结果回填

无论成败,把 verify.sh 输出 + SPIC 结果记入 `notes/`,并同步主 README 状态表。

## 五、回滚预案(三级)

| 级别 | 操作 | 适用 |
|---|---|---|
| 1. 模块级 | `adb shell su -c 'touch /data/adb/modules/<id>/disable'` → 重启 | 替代模块异常但系统能起;**同时把设置里的 Zygisk 开回来** |
| 2. 安全模式 | 开机动画出现前**按住 音量上+下** 不放 → Magisk safe mode(全模块禁用)启动 | adb 都连不上时 |
| 3. 镜像级 | PC 上:`adb pull /sdcard/mzk-backup/` → `fastboot flash boot_b boot_b-magisk30700-...img` | 任何软回滚都失败 |

备份镜像 = Magisk 30.7 patched boot_b,刷回即回到迁移前完整状态(模块数据在
/data 分区,不受影响)。

## 六、已知坑

1. **Magisk 升级后首次启动可能重置设置**(主 README 已记录的 30.7 行为)——Stage 3
   B 节专门检查 `zygisk=0 / denylist=0` 是否保持。
2. **Enforce DenyList 必须 OFF**:NeoZygisk 官方明确警告 Magisk 自带 DenyList 实现
   与它的隐藏机制冲突。它读的是同一个 DenyList 配置菜单,但走自己的注入逻辑。
3. Shamiko 的 `whitelist` 文件继续保留;若 D 节检测出语义丢失,退化方案:关 Shamiko,
   把检测类 app 全部加进 DenyList(blacklist 模式等价替代)。
4. v31.1 的 su 变化(反应式提示移除):adb shell 的 su 授权按 uid 走,一般不受影响;
   但若重装/隐藏 app 后遇到授权丢失,去 Superuser 页手动预授权 `com.android.shell`。
5. 隐藏 Magisk app 后包名随机化,`pm list packages | grep topjohnwu` 查不到属正常,
   用 `pm list packages | grep -i magisk` 或按图标找。

## 七、来源

- [Magisk 官方 changelog(v31.0/v31.1 差异)](https://topjohnwu.github.io/Magisk/changes.html) ·
  [Magisk Releases](https://github.com/topjohnwu/Magisk/releases) ·
  [v31.1 移除 app hiding 的官方说明 issue #10188](https://github.com/topjohnwu/Magisk/issues/10188)
- [JingMatrix/NeoZygisk](https://github.com/JingMatrix/NeoZygisk)(ptrace 注入 / 痕迹清理 / Enforce DenyList 警告)
- [PerformanC/ReZygisk](https://github.com/PerformanC/ReZygisk)(自定义 linker / AGPL / module id 变更)
- [Dr-TSNG/ZygiskNext](https://github.com/Dr-TSNG/ZygiskNext)(闭源声明 / Magisk ≥26402 / 内置 Zygisk 关闭要求)
- [droidrooter — Play Integrity Fix 2026 综述](https://www.droidrooter.com/blog/play-integrity-fix-rooted-android)(31.1 移除 app hiding 提示)
