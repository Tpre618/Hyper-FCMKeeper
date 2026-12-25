# 机制说明

本文记录本模块处理的两条独立链路，以及为什么需要同时处理它们。

## FCM 的两条路径

```text
Google 服务器 ── MCS 长连接 ──> GMS ── c2dm 广播 ──> 目标 App
```

### 1. GMS 侧

- HyperOS 的 Greezer 可以冻结 `com.google.android.gms` 所在 uid；冻结后进程不能处理 socket/心跳。
- `Settings.System.MILLET_NO_RESTRICT_APP` 缺少 GMS 时，Greezer 更容易冻结它。PowerKeeper 会重写该名单，所以需要持续看护。
- 模块同时执行：
  - `MILLET_NO_RESTRICT_APP` 补回 GMS
  - `dumpsys greezer IM GMS disable` 关闭 GMS 专用限制
  - `Settings.System.com.miui.game.allowlist` 补回 GMS（HyperOS 4 夜间冻结豁免）
  - `deviceidle` 白名单和 standby bucket
  - 开机立即 `GCM_RECONNECT`，之后按阈值兜底重连

### 2. 目标 App 侧

GMS 收到消息后，用 `com.google.android.c2dm.intent.RECEIVE` 广播交给目标 App。以下三层都可能阻止拉起：

1. **Aurogon 广播控制**：`Settings.Global.aurogon_enable` 的有效 `broadcastctrl:true` 段需要包含 `包名/com.google.android.c2dm.intent.RECEIVE`。
2. **小米自启动 AppOp**：`MIUIOP(10008)` 和 `MIUIOP(10053)` 需要为 `allow`。
3. **stopped 状态**：被上滑清理或 force-stop 后包处于 `stopped=true`，FCM 广播不能拉起它；需要 `cmd package unstop --user 0 <pkg>`。

模块的处理：

- 开机时对 `WAKE_PACKAGES` 中的每个包写入 Aurogon 托管段、AppOp，并执行一次 unstop。
- Aurogon 写入遵循托管段协议：模块段首 token 后带有本模块专属归属标记（与上游 `dingwen07/hyperos-fcm-fix` 的 `AurogonConfig` 一致），更新时只替换该托管段，不覆盖云端或其它应用的 `broadcastctrl:` 段；当云端有效开关为 `broadcastctrl:false` 时不追加模块段。若云端段已对目标包放行 c2dm 或 `ALL`，不重复写入；同包已有其它 action 时用逗号拼接。
- 后台运行独立监听脚本 `tools/unstop_monitor.sh`（`logcat -b events -s am_kill -v epoch -T 1`），只从当前时刻读取新事件并按启动时间戳过滤，避免回放历史 `am_kill`；收到目标包被杀事件后异步 unstop，不阻塞日志流读取。退出时按 PID 与 cmdline 精确清理本模块进程，不全局 `pkill`。
- 由于 force-stop 一个本来就没有进程的 App 可能不产生 `am_kill` 事件，另有 `UNSTOP_FALLBACK_SEC`（默认 600 秒）低频兜底。
- `cmd package unstop` 只清除 `stopped`，不会启动 App；真正的启动由 FCM 广播完成。

## 白名单检查与构建

ARM64 设备通过 tools/fcm-wait 监听用户 0 的系统配置文件版本和模块 reload 标记。设置变化时按 POLL_SEC 合并检查，正常情况下每 60 秒复核。监听不可用时退回原 Shell 轮询。FCM 连接检查间隔为 POLL_SEC 的三倍。共享存储首次可用后约 30 秒补做一次 unstop，覆盖其他模块延后停止应用的情况。

使用 Android NDK r29 的 clang 在仓库根目录重新编译工具，然后按原流程打包。

    clang --target=aarch64-linux-android28 -std=gnu11 -Os -Wall -Wextra -Werror '-Wl,-z,max-page-size=16384' '-Wl,-s' -o module/tools/fcm-wait build/fcm-wait.c

## 为什么不能只做一层

- 只保 GMS：目标 App 仍可能被 Aurogon、自启动检查或 `stopped` 拦住。
- 只处理目标 App：GMS 被 Greezer 冻结后收不到消息。
- 网络不可达 FCM 时，模块无法解决；本模块不提供代理/VPN。

## WebUI

模块在 `webroot/` 提供 SukiSU / KernelSU 的模块 WebUI：

- 通过 `cmd package query-receivers --brief -a com.google.android.c2dm.intent.RECEIVE` 检测声明 c2dm receiver 的包。
- 与 `pm list packages -3`（或 `ksu.pm().listPackages('user')`）取交集，只显示用户安装的 FCM 应用。
- 使用 `ksu.pm().getPackagesInfo()` 获取应用名称，`ksu://icon/<pkg>` 获取图标；接口不可用时退化为包名。
- 勾选结果保存到 `WAKE_PACKAGES`，后端 `tools/webui.sh` 原子写入配置、立即应用 AppOp/Aurogon/unstop，并写入 `reload` 标记；取消勾选的包恢复 AppOp 为 `default`（不强行改为 `ignore`）。
- 服务主循环检测 `reload` 后调用 `load_config` 重新读取并校验数值/包名；`am_kill` 监听从 `wake.list` 动态读取目标包。

## 验证命令

```sh
su -c "sh /data/adb/modules/gms_cn_complete/tools/status.sh"
su -c "settings get system MILLET_NO_RESTRICT_APP"
su -c "settings get system com.miui.game.allowlist"
su -c "settings get global aurogon_enable"
su -c "cmd appops get org.telegram.messenger 10008"
su -c "cmd appops get org.telegram.messenger 10053"
su -c "dumpsys package org.telegram.messenger | grep -o stopped=[a-z]*"
```

FCM 诊断页：拨号 `*#*#426#*#*`，或 `adb shell am start -n com.google.android.gms/.gcm.GcmDiagnostics`。

## 参考

- [1313mumu/gms-cn-fix](https://github.com/1313mumu/gms-cn-fix)
- [Kr328/HyperOSFCMFix](https://github.com/Kr328/HyperOSFCMFix) 及 [HOWTO.md](https://github.com/Kr328/HyperOSFCMFix/blob/main/docs/HOWTO.md)
- [dingwen07/hyperos-fcm-fix](https://github.com/dingwen07/hyperos-fcm-fix)
- [kooritea/fcmfix](https://github.com/kooritea/fcmfix)
- [ReedGAOOO/FCMGuard-HyperOS](https://github.com/ReedGAOOO/FCMGuard-HyperOS)
- [Howard20181/HyperOS_FCM_Live](https://github.com/Howard20181/HyperOS_FCM_Live)