#!/system/bin/sh
# 公共函数（被 service.sh / post-fs-data.sh / customize.sh / uninstall.sh / tools/*.sh source）
# 放在单独文件里是为了能脱离开机环境单独测试。

GMS=${GMS:-com.google.android.gms}
GSF=${GSF:-com.google.android.gsf}
MILLET_KEY=${MILLET_KEY:-MILLET_NO_RESTRICT_APP}
GAME_KEY=${GAME_KEY:-com.miui.game.allowlist}
NETFILES=${NETFILES:-"/proc/net/tcp /proc/net/tcp6"}

FCM_ACTION="com.google.android.c2dm.intent.RECEIVE"
# 本模块在 aurogon_enable 托管段里的归属标记（段内其它 token 才表示包规则）
AUROGON_MARKER="gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__"

# shellcheck disable=SC2034 # 供 source 本库的其它脚本使用
# 已知声明 cn.google.services 的文件位置（多分区，逐个探测；各脚本共用这一份）
CN_TARGET_FILES="
/system/etc/permissions/services.cn.google.xml
/system/etc/permissions/com.oppo.features.cn_google.xml
/vendor/etc/permissions/services.cn.google.xml
/vendor/etc/permissions/cn.google.services.xml
/product/etc/permissions/services.cn.google.xml
/product/etc/permissions/cn.google.services.xml
/product/etc/sysconfig/cn_feature.xml
/odm/etc/permissions/com.gnss.bds_preference.xml
/my_bigball/etc/permissions/oplus_google_cn_gms_features.xml
/my_product/etc/permissions/oplus_google_cn_gms_features.xml
/my_heytap/etc/permissions/my_heytap_cn_gms_features.xml
"

sget() { settings --user 0 get system "$1" 2>/dev/null; }
sput() { settings --user 0 put system "$1" "$2" >/dev/null 2>&1; }

# 读取配置并规范化：开关只认 0/1，数值非法回退默认，WAKE_PACKAGES 过滤非法包名
# 用法：load_config /path/to/config.conf
load_config() {
  # shellcheck disable=SC1090 # 配置文件路径由调用方传入
  [ -f "$1" ] && . "$1"

  case "$POLL_SEC" in ''|*[!0-9]*) POLL_SEC=5 ;; esac
  [ "$POLL_SEC" -lt 1 ] && POLL_SEC=5
  [ "$POLL_SEC" -gt 3600 ] && POLL_SEC=3600

  case "$RECONNECT_AFTER_SEC" in ''|*[!0-9]*) RECONNECT_AFTER_SEC=90 ;; esac
  [ "$RECONNECT_AFTER_SEC" -lt 10 ] && RECONNECT_AFTER_SEC=90

  case "$UNSTOP_FALLBACK_SEC" in ''|*[!0-9]*) UNSTOP_FALLBACK_SEC=600 ;; esac
  [ "$UNSTOP_FALLBACK_SEC" -lt 60 ] && UNSTOP_FALLBACK_SEC=600

  ENABLE_UNLOCK_CN=${ENABLE_UNLOCK_CN:-0}; [ "$ENABLE_UNLOCK_CN" = "1" ] && ENABLE_UNLOCK_CN=1 || ENABLE_UNLOCK_CN=0
  ENABLE_GREEZER=${ENABLE_GREEZER:-1}; [ "$ENABLE_GREEZER" = "1" ] && ENABLE_GREEZER=1 || ENABLE_GREEZER=0
  ENABLE_MILLET=${ENABLE_MILLET:-1}; [ "$ENABLE_MILLET" = "1" ] && ENABLE_MILLET=1 || ENABLE_MILLET=0
  ENABLE_GAME_ALLOWLIST=${ENABLE_GAME_ALLOWLIST:-1}; [ "$ENABLE_GAME_ALLOWLIST" = "1" ] && ENABLE_GAME_ALLOWLIST=1 || ENABLE_GAME_ALLOWLIST=0
  ENABLE_DOZE=${ENABLE_DOZE:-1}; [ "$ENABLE_DOZE" = "1" ] && ENABLE_DOZE=1 || ENABLE_DOZE=0
  ENABLE_RECONNECT=${ENABLE_RECONNECT:-1}; [ "$ENABLE_RECONNECT" = "1" ] && ENABLE_RECONNECT=1 || ENABLE_RECONNECT=0

  _clean_wake=""
  for _p in ${WAKE_PACKAGES:-}; do
    case "$_p" in
      ''|*[!A-Za-z0-9_.]*) continue ;;
    esac
    case " $_clean_wake " in
      *" $_p "*) ;;
      *) _clean_wake="${_clean_wake:+$_clean_wake }$_p" ;;
    esac
  done
  WAKE_PACKAGES=$_clean_wake
}

# 特性解锁：按完整 <permission ...> / <feature ...> 标签块剔除限制项（支持跨行标签）
# 写完后校验根节点仍在且不含残留限制声明，避免向系统挂载损坏的 XML。
# 用法：strip_cn_features <源文件> <输出文件>
strip_cn_features() {
  _src=$1
  _dst=$2
  [ -s "$_src" ] || return 1
  awk '
    { all = all $0 "\n" }
    END {
      pos = 1; n = length(all); out = ""
      while (pos <= n) {
        rest = substr(all, pos)
        # 找下一个 <permission 或 <feature 标签起点
        p1 = index(rest, "<permission")
        p2 = index(rest, "<feature")
        p = 0
        if (p1 > 0 && (p2 == 0 || p1 < p2)) p = p1
        else if (p2 > 0) p = p2
        if (p == 0) { out = out substr(rest, 1); break }
        # 标签名后面必须是空白、/ 或 >，避免误伤 <permissions 根节点
        after = substr(rest, p, 12)
        if (after ~ /^<(permission|feature)([ \t\r\n\/>])/) {
          gt = index(substr(rest, p), ">")
          if (gt == 0) { bad = 1; break }
          out = out substr(rest, 1, p - 1)
          tag = substr(rest, p, gt)
          if (index(tag, "cn.google.services") == 0 && index(tag, "services_updater") == 0) {
            out = out tag
          }
          pos = pos + p + gt - 1
        } else {
          out = out substr(rest, 1, p + 1)
          pos = pos + p + 1
        }
      }
      if (bad) exit 1
      printf "%s", out
    }
  ' "$_src" > "$_dst" 2>/dev/null || return 1

  [ -s "$_dst" ] || return 1
  grep -q '<permissions' "$_dst" 2>/dev/null || return 1
  grep -q '</permissions>' "$_dst" 2>/dev/null || grep -q '<permissions[^>]*/>' "$_dst" 2>/dev/null || return 1
  ! grep -q -e 'cn\.google\.services' -e 'services_updater' "$_dst" 2>/dev/null
}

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

# ---------- 目标 App 唤醒 ----------

# 纯函数：按上游托管段协议计算合并后的 aurogon_enable 值并打印到 stdout
# - 只剔除/替换含本模块标记的托管段，保留云端/其它应用的所有段
# - base 中最后一个 broadcastctrl:true/false 决定开关；为 false 时不追加托管段
# - base 已放行 c2dm（或 ALL）的包不重复写；base 有同包其它 action 时用逗号追加而非覆盖
aurogon_merge() {
  awk -v raw="$1" -v wake="$2" -v marker="$AUROGON_MARKER" -v action="$FCM_ACTION" '
    function is_fcm(act) {
      if (act == "ALL") return 1
      return ("," act "," ~ ("," action ","))
    }
    BEGIN {
      nsec = 0; enabled = 1
      if (raw != "" && raw != "null") {
        nraw = split(raw, secs, ";")
        for (i = 1; i <= nraw; i++) {
          sec = secs[i]
          nt = split(sec, tok, "#")
          is_managed = 0
          if (tok[1] ~ /^broadcastctrl:/) {
            for (j = 2; j <= nt; j++) if (tok[j] == marker) { is_managed = 1; break }
            if (is_managed) continue
            if (tok[1] ~ /false/) enabled = 0
            else if (tok[1] ~ /true/) enabled = 1
            for (j = 2; j <= nt; j++) {
              sl = index(tok[j], "/")
              if (sl > 1 && sl < length(tok[j])) {
                pkgAct[substr(tok[j], 1, sl - 1)] = substr(tok[j], sl + 1)
              }
            }
          }
          base[++nsec] = sec
        }
      }

      # 拼接 base 段
      baseStr = ""
      for (i = 1; i <= nsec; i++) baseStr = baseStr (i > 1 ? ";" : "") base[i]

      if (enabled == 0 || wake == "") { printf "%s", baseStr; exit 0 }

      nwant = split(wake, want, /[ \t\n]+/)
      tokens = ""
      ntok = 0
      for (i = 1; i <= nwant; i++) {
        p = want[i]
        if (p == "") continue
        act = pkgAct[p]
        if (act != "" && is_fcm(act)) continue
        if (act != "") act = act "," action
        else act = action
        tokens = tokens "#" p "/" act
        ntok++
      }
      if (ntok == 0) { printf "%s", baseStr; exit 0 }
      managed = "broadcastctrl:true#" marker tokens
      printf "%s%s%s", baseStr, (baseStr != "" ? ";" : ""), managed
    }
  '
}

# 写入合并后的 aurogon_enable（值未变化不写；空值删除该 key）
apply_aurogon_value() {
  _cur=$1
  _new=$2
  _reason=$3
  [ "$_new" = "$_cur" ] && return 0
  if [ -z "$_new" ]; then
    settings --user 0 delete global aurogon_enable >/dev/null 2>&1 && log "$_reason"
  else
    settings --user 0 put global aurogon_enable "$_new" >/dev/null 2>&1 && log "$_reason"
  fi
}

ensure_aurogon() {
  cur=$(settings --user 0 get global aurogon_enable 2>/dev/null)
  [ "$cur" = "null" ] && cur=""
  new=$(aurogon_merge "$cur" "${WAKE_PACKAGES:-}")
  apply_aurogon_value "$cur" "$new" "Aurogon: 已更新目标 App c2dm 规则"
}

clear_aurogon() {
  cur=$(settings --user 0 get global aurogon_enable 2>/dev/null)
  [ "$cur" = "null" ] && cur=""
  new=$(aurogon_merge "$cur" "")
  apply_aurogon_value "$cur" "$new" "Aurogon: 已移除本模块规则"
}

# 小米自启动 AppOp：10008 + 10053
ensure_wake_appops() {
  [ -z "$WAKE_PACKAGES" ] && return 0
  for p in $WAKE_PACKAGES; do
    cmd appops set --user 0 "$p" 10008 allow >/dev/null 2>&1
    cmd appops set --user 0 "$p" 10053 allow >/dev/null 2>&1
  done
}

# 恢复系统默认自启动策略（用于 WebUI 取消勾选 / 卸载清理）
reset_appops_for() {
  for _p in ${1:-}; do
    cmd appops set --user 0 "$_p" 10008 default >/dev/null 2>&1
    cmd appops set --user 0 "$_p" 10053 default >/dev/null 2>&1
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

# 检查 PID 存活且 /proc/<pid>/cmdline 包含指定标记，避免复用旧 PID 误判
pid_matches() {
  _pid=$1
  _needle=$2
  case "$_pid" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_pid" != "$$" ] || return 1
  kill -0 "$_pid" 2>/dev/null || return 1
  [ -r "/proc/$_pid/cmdline" ] || return 1
  _cmd=$(tr '\000' ' ' < "/proc/$_pid/cmdline" 2>/dev/null)
  case "$_cmd" in
    *"$_needle"*) return 0 ;;
  esac
  return 1
}

is_service_running() {
  _moddir=$1
  [ -f "$_moddir/pid" ] || return 1
  _pid=$(cat "$_moddir/pid" 2>/dev/null)
  pid_matches "$_pid" "$_moddir/service.sh"
}

is_unstop_monitor_running() {
  _moddir=$1
  [ -f "$_moddir/unstop.pid" ] || return 1
  _pid=$(cat "$_moddir/unstop.pid" 2>/dev/null)
  pid_matches "$_pid" "unstop_monitor.sh"
}

# 列出属于本模块的监听脚本 PID（含其 fork 出的子 shell），排除当前进程
list_monitor_pids() {
  _moddir=$1
  for _pdir in /proc/[0-9]*; do
    [ -d "$_pdir" ] || continue
    _pid=${_pdir#/proc/}
    [ "$_pid" != "$$" ] || continue
    [ -r "$_pdir/cmdline" ] || continue
    _cmd=$(tr '\000' ' ' < "$_pdir/cmdline" 2>/dev/null)
    case "$_cmd" in
      *"$_moddir/tools/unstop_monitor.sh"*) echo "$_pid" ;;
    esac
  done
}

# 列出模块启动的 am_kill logcat 进程（按参数精确匹配，不用 pkill -f）
list_monitor_logcat_pids() {
  for _pdir in /proc/[0-9]*; do
    [ -r "$_pdir/cmdline" ] || continue
    _ok_logcat=0; _ok_kill=0
    for _arg in $(tr '\000' ' ' < "$_pdir/cmdline" 2>/dev/null); do
      case "$_arg" in
        logcat|*/logcat) _ok_logcat=1 ;;
        am_kill) _ok_kill=1 ;;
      esac
    done
    [ "$_ok_logcat" = "1" ] && [ "$_ok_kill" = "1" ] && echo "${_pdir#/proc/}"
  done
}

start_unstop_monitor() {
  [ -z "$WAKE_PACKAGES" ] && return 0
  if is_unstop_monitor_running "$MODDIR"; then return 0; fi
  rm -f "$MODDIR/unstop.pid"
  (
    exec sh "$MODDIR/tools/unstop_monitor.sh"
  ) >/dev/null 2>&1 &
  echo $! > "$MODDIR/unstop.pid"
  log "已启动 am_kill 监听（事件驱动 unstop）"
}

stop_unstop_monitor() {
  _pids="$(list_monitor_pids "$MODDIR") $(list_monitor_logcat_pids)"
  for _p in $_pids; do
    kill "$_p" 2>/dev/null
  done
  rm -f "$MODDIR/unstop.pid"
}
