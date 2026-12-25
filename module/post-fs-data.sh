#!/system/bin/sh
# 开机早期（system_server 起来之前）执行：把国行特性声明文件换成去限制版本。
# 只用 mount -o bind，不修改任何分区内容，卸载模块重启即恢复。

MODDIR=${0%/*}
. "$MODDIR/common/lib.sh"

load_config "$MODDIR/common/config.conf"

LOG="$MODDIR/run.log"
log() { echo "$(date '+%m-%d %H:%M:%S') [pf] $*" >>"$LOG"; }

# 清理上一轮开机遗留的 PID 文件（重启后旧 PID 可能已被其它系统进程占用）
rm -f "$MODDIR/pid" "$MODDIR/unstop.pid" "$MODDIR"/unstop.events.*

[ "$ENABLE_UNLOCK_CN" = "1" ] || { log "ENABLE_UNLOCK_CN=0，跳过特性解锁"; exit 0; }

OVL="$MODDIR/overlay"
mkdir -p "$OVL"

n=0
for src in $CN_TARGET_FILES; do
  [ -f "$src" ] || continue
  # 只处理真正含限制声明的文件
  grep -q -e 'cn\.google\.services' -e 'services_updater' "$src" 2>/dev/null || continue

  name=$(echo "$src" | tr '/' '_')
  out="$OVL/$name"
  if ! strip_cn_features "$src" "$out"; then
    log "跳过 $src：改写后未通过 XML 完整性校验，保持原样"
    continue
  fi
  chmod 0644 "$out"
  # system_server 以 system_file 上下文读取，上下文不对会导致解析失败
  chcon u:object_r:system_file:s0 "$out" 2>/dev/null

  if mount -o ro,bind "$out" "$src" 2>>"$LOG"; then
    log "已替换 $src"
    n=$((n + 1))
  else
    log "替换失败（分区已独立挂载？）: $src"
  fi
done

log "特性解锁完成，共处理 $n 个文件"
