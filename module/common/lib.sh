#!/system/bin/sh
# 公共函数（被 service.sh / tools/status.sh source）
# 放在单独文件里是为了能脱离开机环境单独测试。

GMS=${GMS:-com.google.android.gms}
GSF=${GSF:-com.google.android.gsf}
MILLET_KEY=${MILLET_KEY:-MILLET_NO_RESTRICT_APP}
GAME_KEY=${GAME_KEY:-com.miui.game.allowlist}
NETFILES=${NETFILES:-"/proc/net/tcp /proc/net/tcp6"}

sget() { settings --user 0 get system "$1" 2>/dev/null; }
sput() { settings --user 0 put system "$1" "$2" >/dev/null 2>&1; }

# 小米「无限制」名单（逗号分隔）里必须有 GMS，否则 Greezer 息屏 10 秒就冻结
ensure_millet() {
  cur=$(sget "$MILLET_KEY")
  [ "$cur" = "null" ] && cur=""
  # PowerKeeper 重写列表时可能瞬时读到空值；重试几次，避免把其它条目覆盖掉
  retry=0
  while [ -z "$cur" ] && [ "$retry" -lt "${MILLET_RETRY:-3}" ]; do
    sleep "${MILLET_RETRY_SLEEP:-1}"
    cur=$(sget "$MILLET_KEY")
    [ "$cur" = "null" ] && cur=""
    retry=$((retry + 1))
  done
  case ",$(echo "$cur" | tr -d ' ')," in
    *",$GMS,"*) return 0 ;;
  esac
  if [ -z "$cur" ]; then new="$GMS"; else new="$cur, $GMS"; fi
  sput "$MILLET_KEY" "$new" && log "MILLET_NO_RESTRICT_APP: 补回 $GMS（原值：$cur）"
}

# HyperOS 4 夜间 deep doze 冻结豁免（下划线分隔的游戏预下载共用名单）
# 尾部下划线用于打破框架「同值不重载」的缓存
ensure_game() {
  cur=$(sget "$GAME_KEY")
  [ "$cur" = "null" ] && cur=""
  case "_${cur}_" in
    *"_${GMS}_"*) return 0 ;;
  esac
  base=$(echo "$cur" | sed 's/_*$//')
  if [ -z "$base" ]; then new="${GMS}"; else new="${base}_${GMS}"; fi
  sput "$GAME_KEY" "${new}_" && log "夜间冻结豁免：补回 $GMS"
}

# Greezer 的 GMS 专用限制（系统重启后需重新下发）
greezer_off() {
  if dumpsys greezer IM GMS disable >/dev/null 2>&1; then
    log "Greezer: 已下发 GMS 限制关闭"
  else
    log "Greezer: dumpsys 命令不可用（ROM 差异，跳过）"
  fi
}

# Android 层保底
ensure_doze() {
  cmd deviceidle whitelist +"$GMS" >/dev/null 2>&1
  cmd deviceidle whitelist +"$GSF" >/dev/null 2>&1
  am set-standby-bucket "$GMS" active >/dev/null 2>&1
}

gms_uid() {
  # 注意：pm 的包名过滤是子串匹配，会同时列出 com.google.android.gms.*，
  # 这里必须精确匹配 package:com.google.android.gms，否则会取到错误 uid。
  pm list packages -U "$GMS" 2>/dev/null \
    | awk -v pkg="package:$GMS" '$1 == pkg { split($2, a, ":"); print a[2]; exit }'
}

# FCM 长连接：到 5228/5229/5230（0x146C-0x146E）的 ESTABLISHED 连接
fcm_up() {
  awk -v u="$1" '
    $4=="01" {
      p=substr($3, index($3,":")+1)
      if (p=="146C" || p=="146D" || p=="146E") {
        if (u=="" || $8+0==u+0) { ok=1; exit }
      }
    }
    END { if (ok) exit 0; exit 1 }' $NETFILES 2>/dev/null
}

has_network() {
  ip route show default 2>/dev/null | grep -q default && return 0
  ip route show table all 2>/dev/null | grep -q default
}

fcm_conn_count() {
  awk -v u="$1" '$4=="01" {
      p=substr($3, index($3,":")+1)
      if (p=="146C" || p=="146D" || p=="146E") { if (u=="" || $8+0==u+0) n++ }
    } END { print n+0 }' $NETFILES 2>/dev/null
}

thaw_and_reconnect() {
  am broadcast --user 0 -a com.xiaomi.mipush.REFRESH_WHITE_LIST_ACTION -p android \
    --es pkgName "$GMS" --ei option -1 >/dev/null 2>&1
  am broadcast --user 0 -a com.google.android.intent.action.GCM_RECONNECT -p "$GMS" >/dev/null 2>&1
  log "FCM 兜底：已触发解冻 + 重连"
}

# ---------- 目标 App 唤醒（事件驱动） ----------

# 把 WAKE_PACKAGES 里的包加入 Aurogon 的 c2dm 广播白名单，并保留其它段
ensure_aurogon() {
  cur=$(settings --user 0 get global aurogon_enable 2>/dev/null)
  [ "$cur" = "null" ] && cur=""
  base=$(echo "$cur" | tr ';' '\n' | grep -v 'gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__' | paste -sd';' - 2>/dev/null)
  if [ -z "$WAKE_PACKAGES" ]; then
    if [ -z "$base" ]; then
      if [ -n "$cur" ]; then
        settings --user 0 delete global aurogon_enable >/dev/null 2>&1 && log "Aurogon: 已移除目标 App 规则"
      fi
    elif [ "$base" != "$cur" ]; then
      settings --user 0 put global aurogon_enable "$base" >/dev/null 2>&1 && log "Aurogon: 已移除目标 App 规则"
    fi
    return 0
  fi

  # 系统/云端若下发 broadcastctrl:false，不要追加 true 把它覆盖掉
  bctrl=1
  if [ -n "$base" ]; then
    old_ifs=$IFS
    IFS=';'
    for sec in $base; do
      IFS=$old_ifs
      case "$sec" in
        *broadcastctrl:*)
          hdr=${sec%%#*}
          case "$hdr" in
            *true*) bctrl=1 ;;
            *false*) bctrl=0 ;;
          esac
          ;;
      esac
    done
    IFS=$old_ifs
  fi
  if [ "$bctrl" = "0" ]; then
    if [ "$base" != "$cur" ]; then
      if [ -z "$base" ]; then
        settings --user 0 delete global aurogon_enable >/dev/null 2>&1
      else
        settings --user 0 put global aurogon_enable "$base" >/dev/null 2>&1
      fi
      log "Aurogon: 检测到 broadcastctrl:false，已移除本模块规则"
    fi
    return 0
  fi

  tokens="gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__"
  for p in $WAKE_PACKAGES; do
    tokens="$tokens#$p/com.google.android.c2dm.intent.RECEIVE"
  done
  section="broadcastctrl:true#$tokens"
  if [ -n "$base" ]; then new="$base;$section"; else new="$section"; fi
  if [ "$new" != "$cur" ]; then
    settings --user 0 put global aurogon_enable "$new" >/dev/null 2>&1 && log "Aurogon: 已写入目标 App c2dm 规则"
  fi
}

# 小米自启动 AppOp：10008 + 10053
ensure_wake_appops() {
  [ -z "$WAKE_PACKAGES" ] && return 0
  for p in $WAKE_PACKAGES; do
    cmd appops set --user 0 "$p" 10008 allow >/dev/null 2>&1
    cmd appops set --user 0 "$p" 10053 allow >/dev/null 2>&1
  done
}

ensure_wake_permissions() {
  ensure_wake_appops
  ensure_aurogon
}

unstop_wake_packages() {
  [ -z "$WAKE_PACKAGES" ] && return 0
  for p in $WAKE_PACKAGES; do
    cmd package unstop --user 0 "$p" >/dev/null 2>&1
  done
}

# 事件驱动：监听 am_kill，目标包被 SwipeUpClean/force-stop 后立即 unstop
start_unstop_monitor() {
  [ -z "$WAKE_PACKAGES" ] && return 0
  PIDF="$MODDIR/unstop.pid"
  if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then return 0; fi
  (
    while true; do
      logcat -b events -s am_kill -v brief 2>/dev/null | while read -r line; do
        for p in $(cat "$MODDIR/wake.list" 2>/dev/null); do
          case "$line" in
            *",$p,"*)
              sleep 1
              cmd package unstop --user 0 "$p" >/dev/null 2>&1
              log "检测到 $p 被停止，已 unstop"
              ;;
          esac
        done
      done
      sleep 2
    done
  ) &
  echo $! > "$PIDF"
  log "已启动 am_kill 监听（事件驱动 unstop）"
}
stop_unstop_monitor() {
  if [ -f "$MODDIR/unstop.pid" ]; then
    kill "$(cat "$MODDIR/unstop.pid")" 2>/dev/null
    rm -f "$MODDIR/unstop.pid"
  fi
  pkill -f 'logcat -b events -s am_kill -v brief' 2>/dev/null
}