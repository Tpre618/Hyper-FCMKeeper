#!/system/bin/sh
# 卸载时清理：只移除本模块自己加进去的 GMS 条目，保留你自己设过的其它条目。
# （特性解锁用的 bind mount 由 root 管理器在卸载重启后自动消失）

MODDIR=${0%/*}
GMS=com.google.android.gms

cur=$(settings --user 0 get system MILLET_NO_RESTRICT_APP 2>/dev/null)
if [ -n "$cur" ] && [ "$cur" != "null" ]; then
  new=$(echo "$cur" | tr ',' '\n' | sed 's/^ *//;s/ *$//' | grep -v -x "$GMS" | paste -s -d, - 2>/dev/null)
  if [ -z "$new" ]; then
    settings --user 0 delete system MILLET_NO_RESTRICT_APP 2>/dev/null
  else
    settings --user 0 put system MILLET_NO_RESTRICT_APP "$new" 2>/dev/null
  fi
fi

g=$(settings --user 0 get system com.miui.game.allowlist 2>/dev/null)
if [ -n "$g" ] && [ "$g" != "null" ]; then
  new=$(echo "$g" | tr '_' '\n' | grep -v -x "$GMS" | paste -s -d_ - 2>/dev/null)
  settings --user 0 put system com.miui.game.allowlist "$new" 2>/dev/null
fi

# 停止 am_kill 监听
if [ -f "$MODDIR/unstop.pid" ]; then
  kill "$(cat "$MODDIR/unstop.pid")" 2>/dev/null
  rm -f "$MODDIR/unstop.pid"
fi
pkill -f 'logcat -b events -s am_kill -v brief' 2>/dev/null

# 移除本模块写入的 Aurogon 段（保留其它模块/系统写入的段）
a=$(settings --user 0 get global aurogon_enable 2>/dev/null)
if [ -n "$a" ] && [ "$a" != "null" ]; then
  new=$(echo "$a" | tr ';' '\n' | grep -v 'gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__' | paste -sd';' - 2>/dev/null)
  if [ -z "$new" ]; then
    settings --user 0 delete global aurogon_enable 2>/dev/null
  else
    settings --user 0 put global aurogon_enable "$new" 2>/dev/null
  fi
fi