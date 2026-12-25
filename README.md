# Hyper-FCMKeeper

> [!NOTE]
> 早期版本由 DeepSeek 辅助开发。v1.2.4 起的事件监听与首解补查由 Codex 辅助实现。

国行 Xiaomi HyperOS 的 GMS 补全与 FCM 保活模块（Magisk / KernelSU / APatch）。

[![License](https://img.shields.io/github/license/Tpre618/Hyper-FCMKeeper)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Tpre618/Hyper-FCMKeeper)](https://github.com/Tpre618/Hyper-FCMKeeper/releases)

> 基于 [1313mumu/gms-cn-fix](https://github.com/1313mumu/gms-cn-fix) v1.0.0 修改。
> 实测环境：Xiaomi 15（24129PN74C），HyperOS 4.0.4.0.XOCCNXM，Android 17，KernelSU（SukiSU Ultra v4.1.3）。

## v1.2.6 更新

[下载刷机包 Hyper-FCMKeeper.zip](https://github.com/Tpre618/Hyper-FCMKeeper/releases/latest/download/Hyper-FCMKeeper.zip) · [更新日志](CHANGELOG.md) · [工作原理与构建](docs/mechanism.md)

ARM64 设备优先监听系统设置变化，空闲时每 60 秒复核白名单。监听不可用时会回退到原有轮询。默认每 15 秒检查 FCM 长连接，连续离线 90 秒后尝试重连，两次重连至少间隔 120 秒。

首次解锁后，部分模块会重新挂载 APK 并停止相关应用。等共享存储可用后，FCMKeeper 会在约 30 秒后补做一次唤醒名单检查。可以在 WebUI 查看服务与连接数，在状态脚本中确认目标应用为 `stopped=false`。连接数优先统计 GMS 到 5228–5230 端口的已建立 TCP 连接。常规端口无连接时，再检查 GCM 服务是否明确报告 mtalk 443 在线。部分 GMS 版本的诊断输出不同，可能无法识别备用连接。实际推送到达仍取决于网络和应用注册状态。

## 功能

- **GMS 防冻结**：维护 `MILLET_NO_RESTRICT_APP`、关闭 Greezer 对 GMS 的专用限制、维护 HyperOS 4 的 `com.miui.game.allowlist`、补充 deviceidle 白名单。
- **目标 App 唤醒**：为 `WAKE_PACKAGES` 中的 App 写入 Aurogon 的 `c2dm` 广播规则、设置小米自启动 AppOp（10008/10053）、清除 `stopped` 状态。
- **事件驱动 unstop**：用 `logcat -b events -s am_kill` 监听目标 App 被上滑清理/force-stop，立即执行 `cmd package unstop`；另有 10 分钟低频兜底。
- **FCM 重连**：开机立即尝试一次 `GCM_RECONNECT`，之后保留 90 秒兜底。
- **可选特性解锁**：移除 `cn.google.services` / `services_updater` 声明（默认关闭，见下方隐私说明）。
- **WebUI**：在 SukiSU / KernelSU 模块页打开，自动检测用户安装的 FCM 应用，勾选后保存并立即应用。
- **状态工具**：`tools/status.sh` 显示 GMS 冻结状态、FCM 连接、目标 App 的 stopped/AppOp/Aurogon 状态。

## 实现原理

FCM 有两条独立路径：

```text
Google 服务器 ── MCS 长连接 ──> GMS ── c2dm 广播 ──> 目标 App
```

- **GMS 侧**：HyperOS 的 Greezer 会冻结 GMS，冻结后 socket 不能收发消息；`MILLET_NO_RESTRICT_APP`、Greezer 限制、游戏允许名单和 deviceidle 白名单共同保 GMS。
- **目标 App 侧**：GMS 收到消息后用 `com.google.android.c2dm.intent.RECEIVE` 广播交给目标 App。国行 HyperOS 的 Aurogon 广播控制、小米自启动检查、`stopped` 状态都可能阻止广播拉起 App。本模块分别处理这三层。
- **模块不绕过网络封锁**：如果设备网络无法到达 Google 的 FCM 服务器，任何模块都无法让 FCM 工作；本模块只处理系统冻结/唤醒/停止状态。

## 兼容性

- v1.2.4 重启实测：Xiaomi 15，HyperOS 4.0.5.0.XOCCNXM，Android 17，SukiSU Nova。
- 早期实测：Xiaomi 15（24129PN74C），HyperOS 4.0.4.0.XOCCNXM，Android 17，KernelSU（SukiSU Ultra v4.1.3）。
- 其它国行 HyperOS 3/4 机型理论上适用，但未逐台验证；命令缺失时脚本会跳过。
- 不适用于非 HyperOS 系统。

## 安装

1. 从 [Releases](https://github.com/Tpre618/Hyper-FCMKeeper/releases) 下载 `Hyper-FCMKeeper.zip`。
2. Magisk：模块 → 从本地安装 → 选择 zip → 重启。
3. KernelSU / APatch：直接刷入 zip → 重启。

模块 id 为 `gms_cn_complete`，可直接覆盖原版 `gms-cn-fix`。

## WebUI

在 SukiSU / KernelSU 的模块页点击 **WebUI** 打开。

- 自动检测用户安装的、声明 `com.google.android.c2dm.intent.RECEIVE` 的 FCM 应用。
- 勾选需要“无后台也能收推送”的应用，点击“保存并应用”。
- 保存会更新 `WAKE_PACKAGES`，并通过 `reload` 标记让服务在几秒内重新读取配置、应用 Aurogon/AppOp/unstop。
- 只显示用户安装的应用；系统组件（GMS、Play Store、Find Device、IMS 等）默认排除。Gmail 安装后会自动出现。
- 如果 SukiSU 的 `ksu.pm` / 图标接口不可用，列表会退化为包名，不影响选择。
- 模块卡片只保留 WebUI“打开”按钮，不再显示执行按钮。
- WebUI 需要 KernelSU / SukiSU 管理器支持；Magisk 没有原生 WebUI，可手动编辑 `config.conf`。
- 全选会增加后台唤醒和耗电，请按需选择。

## 配置

配置文件：`/data/adb/modules/gms_cn_complete/common/config.conf`。WebUI 保存会自动应用 `WAKE_PACKAGES`；手动修改后重启生效，或 `su -c "touch /data/adb/modules/gms_cn_complete/reload"` 立即热加载（其中 `ENABLE_UNLOCK_CN` 必须重启生效）。配置数值非法时会自动回退到默认值。

```sh
ENABLE_UNLOCK_CN=0        # 可选：放开 cn.google.services 特性（位置记录/Timeline）
ENABLE_GREEZER=1          # 关闭 Greezer 对 GMS 的专用限制
ENABLE_MILLET=1           # 维护 MILLET_NO_RESTRICT_APP
ENABLE_GAME_ALLOWLIST=1   # 维护 com.miui.game.allowlist（HyperOS 4 夜间冻结豁免）
ENABLE_DOZE=1             # deviceidle 白名单 + standby bucket
ENABLE_RECONNECT=1        # FCM 长连接兜底重连
POLL_SEC=5                # 名单复核最小间隔和兼容模式轮询间隔
RECONNECT_AFTER_SEC=90    # 连续无 FCM 连接多少秒触发重连
WAKE_PACKAGES="org.telegram.messenger"  # WebUI 管理；需要 FCM 唤醒的目标 App，空格分隔
UNSTOP_FALLBACK_SEC=600   # am_kill 事件覆盖不到时的低频 unstop 兜底
```

### 关于 `ENABLE_UNLOCK_CN`

默认 `0`。设为 `1` 会放开 Google 位置记录、地图时间线、Web 版 Play「我的设备」，同时也会把设备真实位置（在中国）上报给 Google，可能污染账号/出口 IP 的地理画像（俗称「IP 送中」）。只想要 FCM 保活时保持 `0` 即可。

### 关于 `WAKE_PACKAGES`

列出的每个包会在开机时：

- 把 `MIUIOP(10008)`、`MIUIOP(10053)` 设为 `allow`
- 在 `Settings.Global.aurogon_enable` 中写入 `包名/com.google.android.c2dm.intent.RECEIVE`
- 执行一次 `cmd package unstop --user 0 <pkg>`

之后如果该包被上滑清理（`SwipeUpClean`）或 force-stop，`am_kill` 监听会立即 unstop。`cmd package unstop` 只清除 `stopped` 标志，不会启动 App；真正的启动由 FCM 广播触发。

## 验证

```sh
su -c "sh /data/adb/modules/gms_cn_complete/tools/status.sh"
```

FCM 诊断页：

- 拨号盘输入 `*#*#426#*#*`
- 或：`adb shell am start -n com.google.android.gms/.gcm.GcmDiagnostics`

日志：`/data/adb/modules/gms_cn_complete/run.log`。

## 卸载

在 Magisk / KernelSU / APatch 中卸载模块并重启。`uninstall.sh` 会：

- 从 `MILLET_NO_RESTRICT_APP` 和 `com.miui.game.allowlist` 中移除 GMS
- 移除本模块托管的 Aurogon 段（保留云端/其它应用的段）
- 停止 `am_kill` 监听
- 将 `WAKE_PACKAGES` 中各 App 的 `MIUIOP(10008/10053)` 恢复为 `default`（系统默认策略）
- 在开启 `ENABLE_DOZE=1` 时移除 GMS / GSF 的 deviceidle 白名单条目

仅 `standby bucket` 不主动回滚（恢复默认由系统自动调度）。

### 发版（维护者）

推送 `v*` tag（例如 `git tag v1.2.3 && git push origin v1.2.3`）后，GitHub Actions 会自动执行 shellcheck、`sh`/`mksh` 双解释器自测、版本一致性检查与 zip 完整性校验，通过后自动创建同名 GitHub Release 并上传 `Hyper-FCMKeeper.zip`，管理器内的在线更新（`update.json`）随之生效。

## 已知限制

- 仅 Xiaomi 15 / HyperOS 4.0.4.0 实测；其它 ROM 的命令/字段可能不同。
- HyperOS 私有实现可能随系统更新变化；失效时需要重新确认 `MILLET_NO_RESTRICT_APP`、`aurogon_enable`、AppOp 10008/10053、`stopped` 等状态。
- Aurogon 规则只覆盖 `c2dm` 广播路径，不覆盖 `startService` / `bindService` / Job 路径。
- 目标 App 仍然需要合理的通知权限/电池设置；模块只处理 FCM 唤醒链路。
- 网络无法到达 FCM 时，模块无法解决。

## 致谢与引用

- [1313mumu/gms-cn-fix](https://github.com/1313mumu/gms-cn-fix) — 上游项目，模块作者 AndroidHarness；本仓库在其 v1.0.0 基础上修改。
- [Kr328/HyperOSFCMFix](https://github.com/Kr328/HyperOSFCMFix) — GMS 保活、Aurogon、自启动 AppOp、清除 stopped 的机制参考；[HOWTO.md](https://github.com/Kr328/HyperOSFCMFix/blob/main/docs/HOWTO.md) 对上下游链路有详细说明。
- [dingwen07/hyperos-fcm-fix](https://github.com/dingwen07/hyperos-fcm-fix) — FCM 保活、自动 unstop、Aurogon/自启动/电池优化管理思路。
- [kooritea/fcmfix](https://github.com/kooritea/fcmfix) — FCM 唤醒 stopped 应用的 LSPosed 方案。
- [ReedGAOOO/FCMGuard-HyperOS](https://github.com/ReedGAOOO/FCMGuard-HyperOS) — `MILLET_NO_RESTRICT_APP` 看护思路。
- [Howard20181/HyperOS_FCM_Live](https://github.com/Howard20181/HyperOS_FCM_Live) — HyperOS 4 FCM 广播/冻结链路研究。

## 贡献者

- **DeepSeek（AI）** — 代码修改、文档、发布（本仓库维护）
- **1313mumu / AndroidHarness** — 上游 `gms-cn-fix` v1.0.0
- 参考与致谢项目见 [CONTRIBUTORS.md](CONTRIBUTORS.md)

## License

MIT，详见 [LICENSE](LICENSE)。