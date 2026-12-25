#!/system/bin/sh
# late_start service：系统起来后常驻看护。
# 依据（实测文档）：HyperOS 在息屏 10 秒后由 Greezer 冻结 com.google.android.gms，
# 且 PowerKeeper 会随时重写 MILLET_NO_RESTRICT_APP，把 shell 加进去的 GMS 抹掉。

MODDIR=${0%/*}
. "$MODDIR/common/lib.sh"

CONF="$MODDIR/common/config.conf"
load_config "$CONF"

LOG="$MODDIR/run.log"
log() { echo "$(date '+%m-%d %H:%M:%S') $*" >>"$LOG"; }
trim_log() { [ -f "$LOG" ] && tail -n 400 "$LOG" >"$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"; }

# 等系统起来，否则 settings / pm 都不可用
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 120 ]; do
  sleep 2
  i=$((i + 1))
done
sleep 5

# 单实例：除检查 PID 存活外，核对 /proc/<pid>/cmdline 确实为本模块 service.sh
PIDF="$MODDIR/pid"
if [ -f "$PIDF" ]; then
  oldpid=$(cat "$PIDF" 2>/dev/null)
  if pid_matches "$oldpid" "$MODDIR/service.sh"; then
    log "已有实例在跑 (pid $oldpid)，退出"
    exit 0
  fi
fi
echo $$ >"$PIDF"

# 退出时只清理属于本 PID 的 pid 文件，避免误删后启动实例的 pid 文件
on_exit() {
  [ "$(cat "$PIDF" 2>/dev/null)" = "$$" ] && rm -f "$PIDF"
}
trap on_exit EXIT
trap 'exit 0' TERM INT

# 若配置中 WAKE_PACKAGES 已清空，清理旧监听
load_config "$CONF"
[ "$ENABLE_GREEZER" = "1" ] && greezer_off

log "启动：POLL=${POLL_SEC}s RECONNECT_AFTER=${RECONNECT_AFTER_SEC}s ROM=$(getprop ro.build.display.id) WAKE=${WAKE_PACKAGES:-无}"

apply_wake_state() {
  echo "$WAKE_PACKAGES" > "$MODDIR/wake.list"
  ensure_wake_permissions
  if [ -n "$WAKE_PACKAGES" ]; then
    unstop_wake_packages
    start_unstop_monitor
  else
    stop_unstop_monitor
  fi
}

apply_wake_state
[ "$ENABLE_DOZE" = "1" ] && ensure_doze

# /proc/uptime 包含休眠时间，避免墙钟校时和高频 date 子进程。
clock_now() {
  if read -r uptime_s _ < /proc/uptime; then
    now=${uptime_s%%.*}
  else
    now=$(date +%s)
  fi
}

# 监听系统设置文件的版本变化。只通过 settings API 读写实际名单。
watcher="$MODDIR/tools/fcm-wait"
revision=""
if [ -x "$watcher" ] && revision=$("$watcher" "$MODDIR" 1 initial 2>/dev/null); then
  log "名单监听：事件模式，60 秒兜底"
else
  log "名单监听不可用，沿用原轮询"
fi
clock_now
# 其它开机模块可能在首次 unstop 后才完成 APK 挂载和 force-stop。
storage_pending=1
unstop_due=$((now + UNSTOP_FALLBACK_SEC))
periodic_ts=$now
uid_ts=$now
fcm_check_ts=$now
last_trim_ts=$now
fcm_down_since=0
last_try=$((now - 120))
uid=""

# 开机立即尝试一次 FCM 重连，不必等阈值兜底
if [ "$ENABLE_RECONNECT" = "1" ]; then
  uid=$(gms_uid)
  if [ -n "$uid" ] && ! fcm_up "$uid" && has_network && ! mtalk_443_up; then
    log "开机：FCM 未连接，立即触发重连"
    thaw_and_reconnect
    last_try=$now
  fi
fi

# 取下一项到期任务，避免频繁唤醒 Shell。
earlier() {
  if [ "$1" -lt "$deadline" ]; then deadline=$1; fi
}
lists_due=0
while true; do
  clock_now

  # WebUI 或手动 touch reload 后重新读取配置并校验
  if [ -f "$MODDIR/reload" ]; then
    rm -f "$MODDIR/reload"
    load_config "$CONF"
    log "配置已重新加载：POLL=${POLL_SEC}s WAKE=${WAKE_PACKAGES:-无}"
    apply_wake_state
    unstop_due=$((now + 30))
    lists_due=0
    uid_ts=$((now - 300))
  fi

  if [ -z "$revision" ] || [ "$now" -ge "$lists_due" ]; then
    last_lists=$now
    [ "$ENABLE_MILLET" = "1" ] && ensure_millet
    [ "$ENABLE_GAME_ALLOWLIST" = "1" ] && ensure_game
    lists_due=$((now + 60))
  fi

  # 定期（300 秒真实时间）对账 doze 白名单、AppOp/Aurogon，并做监听存活检查
  if [ $((now - periodic_ts)) -ge 300 ]; then
    periodic_ts=$now
    [ "$ENABLE_DOZE" = "1" ] && ensure_doze
    ensure_wake_permissions
    if [ -n "$WAKE_PACKAGES" ]; then
      start_unstop_monitor
    else
      stop_unstop_monitor
    fi
  fi

  # 用户可能长时间停留在锁屏，依赖共享存储的模块会在首次解锁后才挂载。
  if [ "$storage_pending" = 1 ] && [ -d /sdcard/Android ]; then
    storage_pending=0
    if [ -n "$WAKE_PACKAGES" ]; then
      unstop_due=$((now + 30))
      log "共享存储已就绪，30 秒内补查目标应用"
    fi
  fi

  # 低频兜底：force-stop 一个本来就没进程的 App 不会产生 am_kill 事件
  if [ -n "$WAKE_PACKAGES" ] && [ "$now" -ge "$unstop_due" ]; then
    unstop_wake_packages
    unstop_due=$((now + UNSTOP_FALLBACK_SEC))
  fi

  if [ "$ENABLE_RECONNECT" = "1" ]; then
    # GMS uid 很少变，5 分钟刷新一次；若 uid 为空则下轮立即重查（例如 GMS 刚装上）
    if [ $((now - uid_ts)) -ge 300 ] || { [ -z "$uid" ] && [ $((now - uid_ts)) -ge "$POLL_SEC" ]; }; then
      uid=$(gms_uid)
      uid_ts=$now
    fi
    # FCM 连接检查按真实时间间隔（默认 15 秒，POLL_SEC 较大时按 POLL_SEC）
    fcm_check_gap=$((POLL_SEC * 3))
    if [ $((now - fcm_check_ts)) -ge "$fcm_check_gap" ]; then
      fcm_check_ts=$now
      if [ -n "$uid" ] && ! fcm_up "$uid"; then
        [ "$fcm_down_since" -eq 0 ] && fcm_down_since=$now
        if [ $((now - fcm_down_since)) -ge "$RECONNECT_AFTER_SEC" ] && [ $((now - last_try)) -ge 120 ] && has_network; then
          # 只在准备发出广播时查询 GMS，避免每轮启动 dumpsys。
          if mtalk_443_up; then
            fcm_down_since=0
          else
            thaw_and_reconnect
            last_try=$now
            fcm_down_since=$now
          fi
        fi
      else
        fcm_down_since=0
      fi
    fi
  else
    fcm_down_since=0
  fi

  [ $((now - last_trim_ts)) -ge 3600 ] && { last_trim_ts=$now; trim_log; }
  if [ -z "$revision" ]; then
    sleep "$POLL_SEC"
    continue
  fi

  # 等到下个到期任务或设置变动，避免其它设置频繁写入饿死 FCM 检查。
  deadline=$lists_due
  earlier "$((periodic_ts + 300))"
  if [ -n "$WAKE_PACKAGES" ]; then
    earlier "$unstop_due"
    if [ "$storage_pending" = 1 ]; then earlier "$((now + POLL_SEC))"; fi
  fi
  if [ "$ENABLE_RECONNECT" = 1 ]; then
    earlier "$((fcm_check_ts + fcm_check_gap))"
    if [ -z "$uid" ]; then earlier "$((uid_ts + POLL_SEC))"; fi
  fi
  clock_now
  delay=$((deadline - now))
  [ "$delay" -gt 0 ] || delay=1
  if next=$("$watcher" "$MODDIR" "$delay" "$revision" 2>/dev/null); then
    if [ "$next" != "$revision" ]; then
      revision=$next
      lists_due=$((last_lists + POLL_SEC))
      if [ "$lists_due" -gt $((last_lists + 60)) ]; then lists_due=$((last_lists + 60)); fi
    fi
  else
    revision=""
    log "设置监听退出，恢复原轮询"
  fi
done
