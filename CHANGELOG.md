# 更新日志

## v1.2.2

- `ensure_millet` 读取 `MILLET_NO_RESTRICT_APP` 为空时重试，避免 PowerKeeper 重写瞬间覆盖其它“无限制”应用。
- `ensure_aurogon` 尊重已有的 `broadcastctrl:false`，不再追加 `broadcastctrl:true` 覆盖云端关闭开关。
- `selftest.sh` 增加 Aurogon 规则合并、`broadcastctrl:false`、MILLET 空读重试测试。
- 模块更新时保留旧的 `config.conf` 用户配置（WebUI 选择的 `WAKE_PACKAGES` 等）。

## v1.2.1

- 删除 `action.sh`，模块卡片只保留 WebUI“打开”按钮。
- 修复 WebUI 应用列表在窄屏下的横向溢出，页面不再被撑宽/缩放。

## v1.2.0

- 新增 SukiSU / KernelSU 模块 WebUI。
- WebUI 自动检测用户安装的 FCM 应用，支持搜索、全选/清空、勾选并保存。
- 保存后写入 `WAKE_PACKAGES`，通过 reload 标记让服务重新读取配置并立即应用 Aurogon、AppOp、unstop。
- 新增 `tools/webui.sh` 后端（status / apply）。
- `am_kill` 监听改为读取 `wake.list`，支持 WebUI 动态更新目标列表。
- 取消勾选的应用会恢复 AppOp 为 `ignore`。

## v1.1.1

- 模块显示名改为 `Hyper-FCMKeeper`，与仓库名一致。
- 版本号更新到 `v1.1.1`。

## v1.1.0

- 基于 `1313mumu/gms-cn-fix` v1.0.0。
- 修复 `gms_uid` 精确匹配，避免 `pm list packages -U` 子串匹配取到错误 uid。
- 缓存 GMS uid（5 分钟刷新），FCM 连接检查从每 5 秒降到每 15 秒。
- 开机立即尝试一次 FCM 重连，不必等 90 秒兜底。
- 新增目标 App 唤醒：
  - `WAKE_PACKAGES` 配置（默认 `org.telegram.messenger`）。
  - 写入 Aurogon `c2dm` 广播规则。
  - 设置小米自启动 AppOp 10008/10053 为 allow。
  - 开机及 `am_kill` 事件后执行 `cmd package unstop`。
  - `UNSTOP_FALLBACK_SEC=600` 低频兜底。
- 默认关闭 `ENABLE_UNLOCK_CN`。
- `status.sh` 增加目标 App 状态、FCM uid 精确显示、权限文件完整列表。
- 模块作者改为 DeepSeek，简介精简为功能说明。

## 上游 v1.0.0

- 初始版本，详见 [1313mumu/gms-cn-fix](https://github.com/1313mumu/gms-cn-fix)。