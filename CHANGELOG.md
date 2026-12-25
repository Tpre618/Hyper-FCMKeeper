# 更新日志

## v1.2.6

- 修复 GMS 使用 mtalk 443 备用连接时的离线误报。WebUI、状态脚本和自动重连会核对 GCM 服务报告的当前端点和客户端在线状态。
- 仅在常规连接缺失且需要显示状态或准备重连时查询 GMS，避免每 15 秒执行 dumpsys。已添加备用端点、客户端离线、普通 HTTPS 与错误端口回归测试。
- 包含 v1.2.5 的事件监听和首次解锁补查。升级后重启并首次解锁，再查看 WebUI。

## v1.2.5

- 修复首次解锁较晚时，应用补查早于 APK 挂载的问题。共享存储就绪后再安排一次补查。
- 包含 v1.2.4 的原生事件监听、白名单复核、WebUI 热加载和应用退出监听优化。ARM64 设备优先使用事件模式，监听不可用时回退到 Shell 轮询。
- 已用 Xiaomi 15、HyperOS 4 和 SukiSU Nova 测试。安装前请核对 WebUI 选择的应用，安装后重启并首次解锁，再查看模块状态。

## v1.2.4

- 白名单按系统设置文件变化复查，最长 60 秒兜底。监听不可用时自动回到原轮询。
- 保留 FCM 连接检查和重连间隔，减少后台命令调用，支持 WebUI 立即触发配置重载。
- 优化目标应用事件处理，开机后补查一次 stopped 状态。

## v1.2.3

- **Aurogon 规则对齐上游托管段协议**：只替换本模块归属标记所在的托管段，不再碰云端/其它应用的 `broadcastctrl` 段；按最后一个 `true/false` 开关判断并尊重 `broadcastctrl:false`；同包已有其它 action 用逗号拼接，云端已放行则不重复写入；卸载/清空只清理本模块托管段。
- **配置健壮性**：抽出 `load_config`，开机与 `reload` 热加载都会校验 `POLL_SEC` / `RECONNECT_AFTER_SEC` / `UNSTOP_FALLBACK_SEC` 和开关值、过滤非法包名；重连间隔改为按真实离线秒数计算，不再受 `POLL_SEC` 大小干扰。
- **PID 与进程清理修复**：`post-fs-data.sh` 开机清理旧 PID 文件；服务与监听存活判断核对 `/proc/<pid>/cmdline`，防止重启后 PID 被其它进程占用导致误判退出；退出只清理本模块自己的 PID 文件。
- **am_kill 监听独立为 `tools/unstop_monitor.sh`**：使用 `-T 1` 并按启动时间戳过滤历史事件，避免启动时回放旧 `am_kill`；`unstop` 后台异步执行不阻塞读取；停止时按 PID/cmdline 精确清理，不再全局 `pkill -f`。
- **特性解锁 XML 安全性**：改用 `awk` 按完整标签块剔除限制声明（支持跨行标签），写入后强制校验根节点闭合、无残留限制字符串，不通过则不挂载。
- **卸载与取消勾选清理**：`uninstall.sh` 额外还原 AppOp 为 `default`、移除 doze 白名单，游戏名单为空时删除该 key 并保留尾下划线格式；WebUI 取消勾选改为恢复 `default` 而非强制 `ignore`。
- **WebUI 体验与健壮性**：`KSU.exec` 增加 30 秒超时避免按钮永久卡死；应用名兜底 `label`/`name`；`pm` 兜底失败不再误报为空列表；搜索时按钮显示「全选搜索结果」；锁定 WebUI 固定显示比例（禁双指捏合/双击缩放 + touch-action + text-size-adjust 固定）；提高暗色模式主按钮对比度。
- **打包与安装器**：`mkzip.sh` 改用 `#!/usr/bin/env bash`、`update-binary` 可执行权限、UTF-8 标志与 Unix version-made-by、临时索引放系统临时目录并自动清理；非 Magisk 兜底安装器优先复用官方 `install_module`，兜底路径支持旧配置合并与失败回滚；`customize.sh` 版本号与限制文件列表统一从 `module.prop` / `lib.sh` 读取。
- **CI 与发版**：新增 shellcheck、mksh 语法检查与 `mksh` 自测、版本一致性校验、zip 权限与 CRLF 校验；推送 `v*` tag 自动创建 GitHub Release 并上传 zip，使 `update.json` 在线更新可用。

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