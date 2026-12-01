# 迁移执行记录 — 2026-11-29

## 执行时间线

| 时间 | 动作 | 结果 |
|---|---|---|
| 17:53 | precheck 基线采集 + boot_b 备份 | ✅ 备份 sha256 校验一致(/sdcard/mzk-backup/ + 本地 notes/)|
| 18:05 | `adb install -r` Magisk v31.0 APK | ✅ Success |
| 18:08 | 提取新 APK assets + lib/arm64-v8a 二进制(magiskboot/magiskinit/magisk/init-ld)| ✅ v31 起二进制在 lib/*.so,需重命名 |
| 18:09 | 从当前 boot 提取 30.7 嵌入 config → 用同参数重打补丁 → new-boot.img | ✅ RC=0,三条 "Failed to patch" 为 Samsung 专用内核补丁不匹配,正常 |
| 18:10 | 刷入 boot_b + 回读 sha256 一致 | ✅ config: KEEPVERITY=false KEEPFORCEENCRYPT=false PREINITDEVICE=metadata |
| 18:11 | 重启 | ✅ slot _b,boot_completed 正常 |
| 18:12 | Stage 1 验证 | ✅ magisk 31000,设置未重置(zygisk=1 denylist=0),4 模块完好,TS-OSS 注入标记 3 |
| 18:20 | 关内置 Zygisk(sqlite)+ 安装 NeoZygisk v2.4 | ✅ 暂存为 module id `zygisksu`,签名校验全过 |
| 18:21 | 重启 | ✅ |
| 18:22 | 迁移后全量验证 | ✅ 见下表 |

## 迁移后栈状态(全部实测)

| 组件 | 状态 |
|---|---|
| Magisk | **31.0 (31000)**,zygisk=0,denylist=0,bootloop=0 |
| NeoZygisk | `zygisk-ptrace64` + `zygiskd64` daemon 在跑;gms.unstable maps 无文件路径痕迹(痕迹清理生效)|
| Shamiko × NeoZygisk | **兼容确认**:`zygiskd64-zygisk_shamiko` companion 进程在列,whitelist 文件 ON |
| PIFork × NeoZygisk | **兼容确认**:`zygiskd64-playintegrityfix` companion 在列;logcat `PIF/Native` 实时改写指纹 |
| TS-OSS | daemon RUNNING,keystore2 注入标记 3,零回归 |
| 指纹 | autopif4 新生成 `rango_beta`(Pixel 10 Pro Fold canary,2026-11-04 发布,预估 12-16 过期);原用户 felix_beta 备份至 custom.pif.prop.bak |

## SPIC 判定结果(核心验收)

| 时点 | 指纹 | 判定 |
|---|---|---|
| 迁移前(17:03,工作台记录) | felix_beta | NO_INTEGRITY |
| 迁移后 18:18 | felix_beta(custom.pif.prop)| NO_INTEGRITY |
| 迁移后 18:24 | rango_beta(新生成)| NO_INTEGRITY |

## 请求链路日志证据(18:24 窗口,全链路正常)

```
PIF/Native:  ro.build.fingerprint realme/... -> google/rango_beta/rango:CANARY/...   ← 伪装生效
PIF/Native:  security_patch 2025-03-01 -> 2026-11-05
TrickyStoreOSS: intercept key gen uid=10238 (Vending)
TrickyStoreOSS: Requested KeyPair alias=integrity.api.key.alias → Generating EC keypair → serving cache  ← 伪造生效
DroidGuard: com.google.ccc.abuse.droidguard.events 注册加速度/旋转传感器采数               ← CTF 在跑
```

## 结论

**迁移工程目标 100% 达成**(Magisk 31.0 + NeoZygisk + 全模块兼容零回归),
**但 BASIC 判定未翻转**。本地环境栈嫌疑全部排除后,拦截层收敛为:

1. **服务端对 TEE-broken 设备的 attestation 全判拒**(工作台第四节的结构性结论;
   TS-OSS 的 `!` 模式伪造链 + 真实 vbmeta.digest(解锁状态)可能就是被拒点)
2. 或设备/账号被 DroidGuard 标记(近期高频测试积累)

## 后续待试(按性价比排序)

1. **A/B 分桶重试**:不同时段(早/午/深夜)各测一次 SPIC,看判定是否波动
2. **TS-OSS 配置实验**:security_patch.txt 的 boot= 段(改 boot 补丁级声明)、
   或研究 TS-OSS 是否可配置不回传真实 vbmeta.digest
3. **Momo/Ruru 检测对比**:确认 NeoZygisk+Shamiko 在 ColorOS 私有检测器下的表现
4. X 登录走 **passkey 绕过**(不依赖完整性,主 README 行动清单第 0 步)
5. 长线:persist 体检评估 TEE 修复可行性(唯一真解)

## 环境备注

- `svc power stayon usb` 已开启(插 USB 时屏幕常亮,拔线恢复)
- VPN 已重连(tun0 UP);重启后需手动连的坑本次已代劳
- 临时脚本均在 /data/local/tmp/mzk_*.sh,可随时清理
