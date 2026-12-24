#!/system/bin/sh
# am_kill 事件监听：由 service.sh 启动，动态读取 $MODDIR/wake.list
# 使用 -T 1 只从新事件开始读，并用启动时间戳过滤掉 logcat 回放的最后一行历史事件。

MODDIR=${0%/*}
[ -f "$MODDIR/../common/lib.sh" ] && MODDIR=$(cd "$MODDIR/.." && pwd)

. "$MODDIR/common/lib.sh"
LOG="$MODDIR/run.log"
log() { echo "$(date '+%m-%d %H:%M:%S') $*" >>"$LOG" 2>/dev/null; }

STOP=0
LPID=""

on_term() {
  STOP=1
  [ -n "$LPID" ] && kill "$LPID" 2>/dev/null
  exit 0
}
trap on_term TERM INT

START_TS=$(date '+%m-%d %H:%M:%S')
last_line=""

while [ "$STOP" = "0" ]; do
  START_TS=$(date '+%m-%d %H:%M:%S')
  # -T 1：从缓冲区末尾开始持续跟随；awk 再按启动时间过滤，避免历史事件回放
  logcat -b events -s am_kill -v brief -T 1 2>/dev/null | while IFS= read -r line; do
    ts=$(echo "$line" | cut -d' ' -f1-2)
    case "$ts" in
      [0-9][0-9]-[0-9][0-9]' '[0-9][0-9]:[0-9][0-9]:[0-9][0-9]) [ "$ts" \< "$START_TS" ] && continue ;;
    esac
    # 同一行不重复处理
    [ "$line" = "$last_line" ] && continue
    last_line="$line"
    for p in $(cat "$MODDIR/wake.list" 2>/dev/null); do
      case "$line" in
        *",$p,"*)
          # 后台执行，不阻塞读取后续事件；连续多条只由包名节流
          (
            sleep 1
            cmd package unstop --user 0 "$p" >/dev/null 2>&1 && log "检测到 $p 被停止，已 unstop"
          ) &
          ;;
      esac
    done
  done
  [ "$STOP" = "1" ] && break
  sleep 2
done
