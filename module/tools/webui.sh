#!/system/bin/sh
# WebUI 后端：状态、保存并应用

MODDIR=${0%/*}
[ -f "$MODDIR/../common/config.conf" ] && MODDIR=$(cd "$MODDIR/.." && pwd)
CONF="$MODDIR/common/config.conf"
LOG="$MODDIR/run.log"

log() { echo "$(date '+%m-%d %H:%M:%S') [webui] $*" >> "$LOG" 2>/dev/null; }

. "$MODDIR/common/lib.sh"

case "$1" in
  status)
    load_config "$CONF"
    if is_service_running "$MODDIR"; then svc=1; else svc=0; fi
    uid=$(gms_uid)
    fcm=0
    [ -n "$uid" ] && fcm=$(fcm_conn_count "$uid")
    version=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n1)
    count=$(echo "$WAKE_PACKAGES" | wc -w | tr -d ' ')
    printf '{"version":"%s","service":%s,"fcm":%s,"gms_uid":"%s","wake_count":%s}\n' "$version" "$svc" "$fcm" "$uid" "$count"
    ;;
  apply)
    shift
    load_config "$CONF"
    old_list="$WAKE_PACKAGES"
    new_list=""
    for p in "$@"; do
      case "$p" in
        ''|*[!A-Za-z0-9_.]*)
          echo "invalid package: $p" >&2
          exit 2
          ;;
      esac
      case " $new_list " in
        *" $p "*) ;;
        *) new_list="${new_list:+$new_list }$p" ;;
      esac
    done

    TMP_CONF="$CONF.webui.$$"
    if ! cp "$CONF" "$TMP_CONF" 2>/dev/null; then
      echo "cannot write config" >&2
      exit 1
    fi
    esc_new=$(printf '%s' "$new_list" | sed 's/[&|\\]/\\&/g')
    if grep -q '^WAKE_PACKAGES=' "$TMP_CONF" 2>/dev/null; then
      sed -i "s|^WAKE_PACKAGES=.*|WAKE_PACKAGES=\"$esc_new\"|" "$TMP_CONF"
    else
      echo "WAKE_PACKAGES=\"$new_list\"" >> "$TMP_CONF"
    fi
    if ! mv -f "$TMP_CONF" "$CONF" 2>/dev/null; then
      rm -f "$TMP_CONF"
      echo "cannot save config" >&2
      exit 1
    fi

    # 被取消勾选的包恢复系统默认自启动策略（不强行改成 ignore，尊重用户手动设置）
    for p in $old_list; do
      case " $new_list " in
        *" $p "*) ;;
        *)
          cmd appops set --user 0 "$p" 10008 default >/dev/null 2>&1
          cmd appops set --user 0 "$p" 10053 default >/dev/null 2>&1
          ;;
      esac
    done

    echo "$new_list" > "$MODDIR/wake.list"
    touch "$MODDIR/reload"
    load_config "$CONF"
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
