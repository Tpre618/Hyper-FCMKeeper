#!/system/bin/sh
# 安装阶段提示（真正生效都在开机后由 post-fs-data.sh / service.sh 完成）

ui_print " "
ui_print "*******************************"
ui_print "  Hyper-FCMKeeper v1.2.2"
ui_print "*******************************"
ui_print "机型：$(getprop ro.product.brand) $(getprop ro.product.model)"
ui_print "ROM ：$(getprop ro.build.display.id)"
ui_print " "

# 脚本执行权限
for f in post-fs-data.sh service.sh uninstall.sh; do
  [ -f "$MODPATH/$f" ] && set_perm "$MODPATH/$f" 0 0 0755
done
[ -d "$MODPATH/tools" ] && set_perm_recursive "$MODPATH/tools" 0 0 0755 0755
[ -f "$MODPATH/common/config.conf" ] && set_perm "$MODPATH/common/config.conf" 0 0 0644

# 体检：列出会处理的国行限制文件
n=0
for f in /product/etc/permissions/cn.google.services.xml \
         /odm/etc/permissions/com.gnss.bds_preference.xml \
         /system/etc/permissions/services.cn.google.xml \
         /vendor/etc/permissions/services.cn.google.xml; do
  [ -f "$f" ] || continue
  n=$((n + 1))
  ui_print "发现限制文件：$f"
done
[ "$n" -eq 0 ] && ui_print "未发现已知的 cn.google.services 文件（特性解锁将跳过）"

if pm list packages 2>/dev/null | grep -q com.google.android.gms; then
  ui_print "GMS：已安装"
else
  ui_print "GMS：未检测到，请先开启「谷歌基础服务」并装好 Google Play"
fi

if [ -f "$MODPATH/common/config.conf" ]; then
  . "$MODPATH/common/config.conf"
  if [ "$ENABLE_UNLOCK_CN" = "1" ]; then
    ui_print "特性解锁：开启（会同时放开位置记录/Timeline）"
  else
    ui_print "特性解锁：关闭（保留国行限制，位置不上报）"
  fi
fi

# 更新时保留旧模块的用户配置（WebUI 选择的 WAKE_PACKAGES、功能开关等）
OLD_CONF=/data/adb/modules/gms_cn_complete/common/config.conf
if [ -f "$OLD_CONF" ] && [ -f "$MODPATH/common/config.conf" ]; then
  while IFS= read -r line; do
    case "$line" in
      [A-Z]*=*)
        key=${line%%=*}
        if grep -q "^$key=" "$MODPATH/common/config.conf"; then
          sed -i "s|^$key=.*|$line|" "$MODPATH/common/config.conf"
        else
          printf '%s\n' "$line" >> "$MODPATH/common/config.conf"
        fi
        ;;
    esac
  done < "$OLD_CONF"
  ui_print "已保留原有配置"
fi

ui_print " "
ui_print "重启后生效；日志：$MODPATH/run.log"
ui_print "开关：$MODPATH/common/config.conf"