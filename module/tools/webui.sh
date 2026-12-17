#!/system/bin/sh
# WebUI 后端：状态、保存并应用

MODDIR=${0%/*}
[ -f "$MODDIR/../common/config.conf" ] && MODDIR=$(cd "$MODDIR/.." && pwd)
CONF="$MODDIR/common/config.conf"
LOG="$MODDIR/run.log"

log() { echo "$(date '+%m-%d %H:%M:%S') [webui] $*" >> "$LOG"; }

valid_pkg() {
  case "$1" in
    ''|*[!A-Za-z0-9_.]*) return 1 ;;
  esac
  return 0
}

case "$1" in
  status)
    . "$CONF" 2>/dev/null
    . "$MODDIR/common/lib.sh"
    pid=$(cat "$MODDIR/pid" 2>/dev/null)
    svc=0
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && svc=1
    uid=$(gms_uid)
    fcm=0
    [ -n "$uid" ] && fcm=$(fcm_conn_count "$uid")
    version=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n1)
    count=$(echo $WAKE_PACKAGES | wc -w | tr -d ' ')
    printf '{"version":"%s","service":%s,"fcm":%s,"gms_uid":"%s","wake_count":%s}\n' "$version" "$svc" "$fcm" "$uid" "$count"
    ;;
  apply)
    shift
    . "$CONF" 2>/dev/null
    old_list="$WAKE_PACKAGES"
    new_list=""
    for p in "$@"; do
      if ! valid_pkg "$p"; then
        echo "invalid package: $p" >&2
        exit 2
      fi
      case " $new_list " in
        *" $p "*) ;;
        *) new_list="$new_list $p" ;;
      esac
    done
    new_list=$(echo "$new_list" | sed 's/^ *//')
    if grep -q '^WAKE_PACKAGES=' "$CONF" 2>/dev/null; then
      sed -i "s|^WAKE_PACKAGES=.*|WAKE_PACKAGES=\"$new_list\"|" "$CONF"
    else
      echo "WAKE_PACKAGES=\"$new_list\"" >> "$CONF"
    fi
    for p in $old_list; do
      case " $new_list " in
        *" $p "*) ;;
        *)
          cmd appops set --user 0 "$p" 10008 ignore >/dev/null 2>&1
          cmd appops set --user 0 "$p" 10053 ignore >/dev/null 2>&1
          ;;
      esac
    done
    echo "$new_list" > "$MODDIR/wake.list"
    touch "$MODDIR/reload"
    . "$CONF" 2>/dev/null
    . "$MODDIR/common/lib.sh"
    ensure_wake_permissions
    unstop_wake_packages
    log "WebUI 保存：WAKE_PACKAGES=\"$new_list\""
    echo ok
    ;;
  *)
    echo "usage: $0 status|apply [pkg...]" >&2
    exit 2
    ;;
esac