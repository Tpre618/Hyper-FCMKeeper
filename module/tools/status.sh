#!/system/bin/sh
# 状态检查（root 跑）。用法：sh /data/adb/modules/gms_cn_complete/tools/status.sh
# Magisk/KernelSU 模块卡片的「操作」按钮调用的也是这个脚本。

MODDIR=${0%/*}
[ -f "$MODDIR/../common/config.conf" ] && MODDIR=$(cd "$MODDIR/.." && pwd)
. "$MODDIR/common/lib.sh"

say() { echo "$1"; }

say "===== 0. 模块状态 ====="
if [ -f "$MODDIR/pid" ] && kill -0 "$(cat "$MODDIR/pid")" 2>/dev/null; then
  say "  服务：运行中 (pid $(cat "$MODDIR/pid"))"
else
  say "  服务：未运行"
fi
[ -f "$MODDIR/common/config.conf" ] && . "$MODDIR/common/config.conf"
say "  配置：UNLOCK_CN=${ENABLE_UNLOCK_CN:-?} GREEZER=${ENABLE_GREEZER:-?} MILLET=${ENABLE_MILLET:-?} GAME=${ENABLE_GAME_ALLOWLIST:-?} DOZE=${ENABLE_DOZE:-?} RECONNECT=${ENABLE_RECONNECT:-?}"

say ""
say "===== 1. 国行特性限制（cn.google.services）====="
hit=0
for f in /system/etc/permissions/services.cn.google.xml \
         /system/etc/permissions/com.oppo.features.cn_google.xml \
         /vendor/etc/permissions/services.cn.google.xml \
         /vendor/etc/permissions/cn.google.services.xml \
         /product/etc/permissions/services.cn.google.xml \
         /product/etc/permissions/cn.google.services.xml \
         /product/etc/sysconfig/cn_feature.xml \
         /odm/etc/permissions/com.gnss.bds_preference.xml \
         /my_bigball/etc/permissions/oplus_google_cn_gms_features.xml \
         /my_product/etc/permissions/oplus_google_cn_gms_features.xml \
         /my_heytap/etc/permissions/my_heytap_cn_gms_features.xml; do
  [ -f "$f" ] || continue
  if grep -q -e 'cn\.google\.services' -e 'services_updater' "$f" 2>/dev/null; then
    say "  未解锁：$f"
    hit=1
  else
    say "  已解锁：$f"
  fi
done
[ "$hit" = "0" ] && say "  （上面全部为「已解锁」表示特性限制已解除）"

say ""
say "===== 2. 小米「无限制」名单 MILLET_NO_RESTRICT_APP ====="
v=$(settings --user 0 get system MILLET_NO_RESTRICT_APP 2>/dev/null)
say "  值：$v"
case ",$(echo "$v" | tr -d ' ')," in
  *",$GMS,"*) say "  GMS：在名单内 ✅" ;;
  *) say "  GMS：不在名单内 ❌（Greezer 会息屏 10 秒后冻结）" ;;
esac

say ""
say "===== 3. HyperOS 4 夜间冻结豁免 com.miui.game.allowlist ====="
g=$(settings --user 0 get system com.miui.game.allowlist 2>/dev/null)
case "_${g}_" in
  *"_${GMS}_"*) say "  GMS：已豁免 ✅" ;;
  *) say "  GMS：未豁免（夜间 deep doze 可能被冻结）" ;;
esac

say ""
say "===== 4. Greezer 专用限制 ====="
dumpsys greezer IM GMS 2>&1 | grep -m1 'mGmsLimitEnabled' || say "  未找到 mGmsLimitEnabled（ROM 可能不支持）"

say ""
say "===== 5. FCM 长连接（5228/5229/5230）====="
u=$(gms_uid)
say "  GMS uid：${u:-未找到}"
if [ -n "$u" ]; then
  say "  FCM 连接数：$(fcm_conn_count "$u")"
  awk -v u="$u" '$4=="01" { p=substr($3, index($3,":")+1);
      if ((p=="146C"||p=="146D"||p=="146E") && $8+0==u+0) { n++; print "  已建立：" $2 " -> " $3 "  uid=" $8 } }
    END { if (!n) print "  ❌ 当前没有 FCM 长连接（可看第 6 项原因）" }' /proc/net/tcp /proc/net/tcp6 2>/dev/null
else
  say "  GMS uid 未找到，跳过 FCM 连接检查"
fi

say ""
say "===== 6. Android 层 doze / standby ====="
cmd deviceidle whitelist 2>/dev/null | grep -i -E 'google' || say "  doze 白名单里没有 google 条目"
am get-standby-bucket "$GMS" 2>/dev/null

say ""
say "===== 7. 目标 App 唤醒 ====="
if [ -z "$WAKE_PACKAGES" ]; then
  say "  WAKE_PACKAGES 为空"
else
  for p in $WAKE_PACKAGES; do
    say "  $p："
    say "    pid：$(pidof "$p" 2>/dev/null || echo 无)"
    st=$(dumpsys package "$p" 2>/dev/null | grep -o 'stopped=[a-z]*' | head -n1 | cut -d= -f2)
    say "    stopped：${st:-未知}"
    say "    10008：$(cmd appops get "$p" 10008 2>/dev/null | head -n1)"
    say "    10053：$(cmd appops get "$p" 10053 2>/dev/null | head -n1)"
    if settings --user 0 get global aurogon_enable 2>/dev/null | grep -q "$p/com.google.android.c2dm.intent.RECEIVE"; then
      say "    Aurogon：已放行 c2dm"
    else
      say "    Aurogon：未放行"
    fi
  done
  if [ -f "$MODDIR/unstop.pid" ] && kill -0 "$(cat "$MODDIR/unstop.pid")" 2>/dev/null; then
    say "  am_kill 监听：运行中"
  else
    say "  am_kill 监听：未运行"
  fi
fi

say ""
say "===== 8. 模块日志（末尾 15 行）====="
tail -n 15 "$MODDIR/run.log" 2>/dev/null || say "  暂无日志"