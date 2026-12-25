#!/system/bin/sh
# am_kill 事件监听：由 service.sh 启动，动态读取 $MODDIR/wake.list
# 使用 -T 1 只从新事件开始读，并用启动时间戳过滤掉 logcat 回放的最后一行历史事件。

MODDIR=${0%/*}
[ -f "$MODDIR/../common/lib.sh" ] && MODDIR=$(cd "$MODDIR/.." && pwd)

. "$MODDIR/common/lib.sh"
LOG="$MODDIR/run.log"
log() { echo "$(date '+%m-%d %H:%M:%S') $*" >>"$LOG" 2>/dev/null; }

# 使用私有管道，退出时只回收自己启动的 logcat。
umask 077
fifo="$MODDIR/unstop.events.$$"
mkfifo "$fifo" || exit 1
LPID=""
on_exit() {
  [ -z "$LPID" ] || kill "$LPID" 2>/dev/null
  rm -f "$fifo"
}
trap on_exit EXIT
trap 'exit 0' TERM INT
last_line=""
while true; do
  # 按 epoch 秒过滤历史回放。非目标事件只用 Shell 内建命令处理。
  start_ts=$(date +%s)
  logcat -b events -s am_kill -v epoch -T 1 > "$fifo" 2>/dev/null &
  LPID=$!
  while read -r line; do
    ts=${line%%.*}
    case "$ts" in ''|*[!0-9]*) continue ;; esac
    [ "$ts" -ge "$start_ts" ] || continue
    [ "$line" = "$last_line" ] && continue
    last_line=$line
    IFS= read -r packages < "$MODDIR/wake.list" || continue
    for p in $packages; do
      case "$line" in
        *",$p,"*)
          (
            sleep 1
            IFS= read -r current < "$MODDIR/wake.list" || exit 0
            case " $current " in
              *" $p "*) cmd package unstop --user 0 "$p" >/dev/null 2>&1 && log "检测到 $p 被停止，已 unstop" ;;
            esac
          ) &
          break ;;
      esac
    done
  done < "$fifo"
  wait "$LPID"
  LPID=""
  sleep 2
done
