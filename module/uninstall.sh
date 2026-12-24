#!/system/bin/sh
# 卸载时清理：只移除本模块写入的配置，保留用户/其它模块设置。

MODDIR=${0%/*}
. "$MODDIR/common/lib.sh"

# 停止 am_kill 监听（按 cmdline 匹配本模块脚本，避免残留子进程）
stop_unstop_monitor

load_config "$MODDIR/common/config.conf"

# 清理本模块维护的 GMS 条目（MILLET / 游戏名单）
cur=$(sget "$MILLET_KEY")
if [ -n "$cur" ] && [ "$cur" != "null" ]; then
  new=$(echo "$cur" | tr ',' '\n' | sed 's/^ *//;s/ *$//' | grep -v -x "$GMS" | paste -s -d, - 2>/dev/null)
  if [ -z "$new" ]; then
    settings --user 0 delete system "$MILLET_KEY" >/dev/null 2>&1
  else
    settings --user 0 put system "$MILLET_KEY" "$new" >/dev/null 2>&1
  fi
fi

g=$(sget "$GAME_KEY")
if [ -n "$g" ] && [ "$g" != "null" ]; then
  new=$(echo "$g" | tr '_' '\n' | grep -v -x "$GMS" | grep -v '^$' | paste -s -d_ - 2>/dev/null)
  if [ -z "$new" ]; then
    settings --user 0 delete system "$GAME_KEY" >/dev/null 2>&1
  else
    settings --user 0 put system "$GAME_KEY" "${new}_" >/dev/null 2>&1
  fi
fi

# 移除本模块托管的 Aurogon 段（保留云端/其它应用的段）
clear_aurogon

# 还原本模块改过的自启动 AppOp，并移除 deviceidle 白名单
if [ -n "$WAKE_PACKAGES" ]; then
  reset_appops_for "$WAKE_PACKAGES"
fi
if [ "$ENABLE_DOZE" = "1" ]; then
  cmd deviceidle whitelist -"$GMS" >/dev/null 2>&1
  cmd deviceidle whitelist -"$GSF" >/dev/null 2>&1
fi

rm -f "$MODDIR/pid" "$MODDIR/reload"
