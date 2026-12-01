# 证据链日志 — 2026-11-29 调试会话

> ⚠️ **本文档是历史存档，结论已被后续工作推翻，仅作排查过程参考。**
>
> 当时（2026-11-29，Magisk + TrickyStore 阶段）得出的"本机无法通过 DEVICE 判定"
> 结论是**错的**。真正原因是 PI 请求因网络问题根本没到达 Google，加上
> PIFork `spoofProvider=1` 与 TrickyStore 冲突。
>
> **2026-12-01 已实测通过 `MEETS_DEVICE_INTEGRITY`**，详见 [../README.md](../README.md) 第三节。
> 本机仍不可达的只有 **STRONG**（无 RKP 身份绑定），这一点结论仍然成立。

## 时间线（关键节点）

| 时间 | 事件 | 证据 |
|---|---|---|
| 15:49 | adb 掉线重连，开始查 X 登录 | `adb devices` |
| 15:52 | 发现 v2rayNG 未连 VPN（tun0 不存在） | `ip addr`、`dumpsys connectivity` |
| 15:55 | 用户报错信息变化："请使用官方X应用" = `LoginError.AttestationDenied` | web 搜索确认 X 强制 Play Integrity |
| 15:59 | 重启部署 TrickyStore 自启 → daemon 静默死亡，0 条日志 | `/cache/magisk.log`（service.sh 被执行）|
| 16:01 | 手动诊断抓到 `verify1 failed / unverified!` | logcat pid 11651/11686 |
| 16:05 | 全量哈希对比：模块文件与官方 1.4.1 完全一致（除 service.sh DEBUG=true）| sha256 逐文件比对 |
| 16:06 | 确认 "verify1" 字符串不在任何官方二进制/源码中（release so 字符串加密） | strings + 源码全量 grep |
| 16:18 | **恢复官方原版 service.sh → daemon 成功启动 + keystore2 注入 `hook success!`** | logcat "Welcome to TrickyStore!" |
| 16:23 | X 登录测试：token 85ms 返回 = Play 商店本地缓存旧判定 | PlayCore StandardIntegrity 日志 |
| 16:25 | 杀 GMS/Vending 强刷缓存后重测 → "出现意外错误"（判定仍未刷新） | Finsky 日志 |
| 16:27 | KeyAttestation 1.8.4 实测：拿到 **Google 根的 RKP 证书链**（Droid CA2/CA3） | 证书链截图 |
| 16:30 | 装官方 Key Attestation CA1 对比：**根指纹 6D:9D:B4:CE... 与 Google 官方发布完全一致** | googleapis.com/attestation/root |
| 16:33 | SPIC 权威判定：**NO_INTEGRITY** | SPIC 截图 |
| 16:40 | 升级 TS-OSS v3.1.0-172（staged，重启生效） | modules_update 目录 |
| 16:44 | 发现 v201-CI 存在（#102 compat 修复），安装 | gh artifacts |
| 16:52 | **抓到 v201 自动模式选错：keygen 直通真 TEE 失败 -10003** | keystore2/Finsky 日志 |
| 16:55 | target.txt 全部加 `!`（强制证书生成模式） | README 确认语法 |
| 16:59 | **重启 daemon 后伪造流程完整跑通（Generating → serving cache）**，判定仍 NO | logcat + SPIC |
| 17:03 | 禁用 PIF 隔离测试：DroidGuard (uid 10232) 的 key 也被伪造交付，**判定仍 NO** | logcat + SPIC |
| 17:05 | 下载 TAKR 49（最新 key），部署重测：仍 NO | SPIC 截图 |
| 17:08 | 解析 TAKR 49 叶子证书：**身份匿名**，Google 服务端匹配规则实锤 | openssl + TEESimulator#313 |

## 核心结论

1. **TrickyStore 1.4.1 "verify1 failed" 根因**：签名自校验覆盖全部模块文件，
   我们改的 service.sh（DEBUG=true）破坏校验。恢复原版即修复。
2. **判定引擎 2026-10 起要求 RKP keybox 与设备严格匹配**（TEESimulator#313 多人确认）。
   收割型 RKP box（TAKR）在非原设备上 = 结构性被拒。
3. 本机（realme GT / SM8350 / ColorOS 14）无工厂证书、无 RKP HAL → 无法自持合法身份。
4. 本机连 BASIC 都没有（#313 用户有 BASIC）→ DroidGuard 客户端环境检测是第二层拦截。

## 遗留配置状态

- TrickyStoreOSS v3.1.0-201 **启用中**（TAKR 49 keybox，target.txt 带 `!` 后缀）
- PIFork：**disable 标记在位**（隔离测试遗留）—— 恢复：删 disable 文件并重启
- SPIC (com.henrikherzig.playintegritychecker)、KeyAttestation (io.github.vvb2060.keyattestation)
  已安装可复测
- TEESimulator v4.0 已评估：因 RSA+ECDSA keybox 缺失 + RoT 收割依赖，本机不可行
