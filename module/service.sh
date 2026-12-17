#!/system/bin/sh
# late_start service：系统起来后常驻看护。
# 依据（实测文档）：HyperOS 在息屏 10 秒后由 Greezer 冻结 com.google.android.gms，
# 且 PowerKeeper 会随时重写 MILLET_NO_RESTRICT_APP，把 shell 加进去的 GMS 抹掉。

MODDIR=${0%/*}
. "$MODDIR/common/config.conf" 2>/dev/null
. "$MODDIR/common/lib.sh"

# 配置缺失/非法时的兜底，避免 sleep "" 空转
case "$POLL_SEC" in ''|*[!0-9]*) POLL_SEC=5 ;; esac
[ "$POLL_SEC" -lt 1 ] && POLL_SEC=5
case "$RECONNECT_AFTER_SEC" in ''|*[!0-9]*) RECONNECT_AFTER_SEC=90 ;; esac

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

# 单实例
PIDF="$MODDIR/pid"
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
  log "已有实例在跑，退出"
  exit 0
fi
echo $$ >"$PIDF"

log "启动：POLL=${POLL_SEC}s ROM=$(getprop ro.build.display.id) WAKE=${WAKE_PACKAGES:-无}"

# ---------- 开机初始化 ----------
[ "$ENABLE_GREEZER" = "1" ] && greezer_off
[ "$ENABLE_DOZE" = "1" ] && ensure_doze
[ "$ENABLE_MILLET" = "1" ] && ensure_millet
[ "$ENABLE_GAME_ALLOWLIST" = "1" ] && ensure_game
ensure_wake_permissions
unstop_wake_packages
echo "$WAKE_PACKAGES" > "$MODDIR/wake.list"
if [ -n "$WAKE_PACKAGES" ]; then start_unstop_monitor; else stop_unstop_monitor; fi
unstop_ts=$(date +%s)

# ---------- 主循环 ----------
cnt=0
miss=0
last_try=0
uid=""
uid_ts=0
fcm_tick=0

# 开机立即尝试一次 FCM 重连，不必等 90 秒兜底
if [ "$ENABLE_RECONNECT" = "1" ]; then
  uid=$(gms_uid)
  uid_ts=$(date +%s)
  if [ -n "$uid" ] && ! fcm_up "$uid" && has_network; then
    log "开机：FCM 未连接，立即触发重连"
    thaw_and_reconnect
    last_try=$uid_ts
  fi
fi

while true; do
  now=$(date +%s)

  # WebUI 保存后通过 reload 标记让服务重新读取配置
  if [ -f "$MODDIR/reload" ]; then
    rm -f "$MODDIR/reload"
    . "$MODDIR/common/config.conf" 2>/dev/null
    echo "$WAKE_PACKAGES" > "$MODDIR/wake.list"
    log "配置已重新加载：WAKE=${WAKE_PACKAGES:-无}"
    ensure_wake_permissions
    unstop_wake_packages
    if [ -n "$WAKE_PACKAGES" ]; then start_unstop_monitor; else stop_unstop_monitor; fi
  fi

  [ "$ENABLE_MILLET" = "1" ] && ensure_millet
  [ "$ENABLE_GAME_ALLOWLIST" = "1" ] && ensure_game

  # 系统重启/换用户后 doze 白名单会被重置，定期重刷
  if [ "$ENABLE_DOZE" = "1" ] && [ $((cnt % 60)) -eq 0 ]; then
    ensure_doze
  fi

  # 每 5 分钟对账目标 App 的 AppOp/Aurogon；am_kill 监听存活检查也在这里
  if [ $((cnt % 60)) -eq 0 ]; then
    ensure_wake_permissions
    if [ -n "$WAKE_PACKAGES" ]; then start_unstop_monitor; fi
  fi

  # 低频兜底：force-stop 一个本来就没进程的 App 不会产生 am_kill 事件
  if [ -n "$WAKE_PACKAGES" ] && [ $((now - unstop_ts)) -ge "${UNSTOP_FALLBACK_SEC:-600}" ]; then
    unstop_wake_packages
    unstop_ts=$now
  fi

  if [ "$ENABLE_RECONNECT" = "1" ]; then
    # GMS uid 很少变，5 分钟刷新一次，避免每 5 秒启动一次 pm
    if [ $((now - uid_ts)) -ge 300 ]; then
      uid=$(gms_uid)
      uid_ts=$now
    fi
    # FCM 连接检查每 3 个轮询（默认 15 秒）一次；90 秒阈值仍然够用
    fcm_tick=$((fcm_tick + 1))
    if [ $((fcm_tick % 3)) -eq 0 ]; then
      if [ -n "$uid" ] && ! fcm_up "$uid"; then
        miss=$((miss + POLL_SEC * 3))
        if [ "$miss" -ge "$RECONNECT_AFTER_SEC" ] && [ $((now - last_try)) -ge 120 ] && has_network; then
          thaw_and_reconnect
          last_try=$now
          miss=0
        fi
      else
        miss=0
      fi
    fi
  fi

  cnt=$((cnt + 1))
  [ $((cnt % 720)) -eq 0 ] && trim_log
  sleep "$POLL_SEC"
done