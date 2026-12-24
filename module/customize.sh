#!/system/bin/sh
# 安装阶段提示（真正生效都在开机后由 post-fs-data.sh / service.sh 完成）
# 官方 install_module 更新安装时：新模块解包到 $MODPATH（通常 modules_update/<id>），
# 旧模块仍在 /data/adb/modules/<id>，因此可以安全读取旧 config.conf 合并用户配置。

MODDIR=$MODPATH
. "$MODDIR/common/lib.sh" 2>/dev/null

VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n1)

ui_print " "
ui_print "*******************************"
ui_print "  Hyper-FCMKeeper ${VER:-unknown}"
ui_print "*******************************"
ui_print "机型：$(getprop ro.product.brand) $(getprop ro.product.model)"
ui_print "ROM ：$(getprop ro.build.display.id)"
ui_print " "

# 脚本执行权限
for f in post-fs-data.sh service.sh uninstall.sh tools/unstop_monitor.sh; do
  [ -f "$MODPATH/$f" ] && set_perm "$MODPATH/$f" 0 0 0755
done
[ -d "$MODPATH/tools" ] && set_perm_recursive "$MODPATH/tools" 0 0 0755 0755
[ -f "$MODPATH/common/config.conf" ] && set_perm "$MODPATH/common/config.conf" 0 0 0644

# 体检：列出会处理的国行限制文件
n=0
for f in $CN_TARGET_FILES; do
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

# 保留旧模块的用户配置：只合并新模板中已有的键（过滤非法键名和行内值里的危险字符）
OLD_CONF="/data/adb/modules/gms_cn_complete/common/config.conf"
if [ -f "$OLD_CONF" ] && [ -f "$MODPATH/common/config.conf" ] && ! cmp -s "$OLD_CONF" "$MODPATH/common/config.conf" 2>/dev/null; then
  TMP_CONF="$MODPATH/common/config.conf.merge.$$"
  if cp "$MODPATH/common/config.conf" "$TMP_CONF" 2>/dev/null; then
    while IFS= read -r line || [ -n "$line" ]; do
      line=$(printf '%s' "$line" | tr -d '\r')
      case "$line" in
        [A-Z]*=*)
          key=${line%%=*}
          val=${line#*=}
          case "$key" in
            ENABLE_UNLOCK_CN|ENABLE_GREEZER|ENABLE_MILLET|ENABLE_GAME_ALLOWLIST|ENABLE_DOZE|ENABLE_RECONNECT|POLL_SEC|RECONNECT_AFTER_SEC|UNSTOP_FALLBACK_SEC|WAKE_PACKAGES) ;;
            *) continue ;;
          esac
          # 去掉 shell 危险字符，仅保留配置允许出现的字符
          case "$val" in *[\;\`\$\(\)\{\}\|\&\<\>]* ) continue ;; esac
          if grep -q "^$key=" "$TMP_CONF"; then
            esc_line=$(printf '%s' "$line" | sed 's/[&|\\]/\\&/g')
            sed -i "s|^$key=.*|$esc_line|" "$TMP_CONF"
          fi
          ;;
      esac
    done < "$OLD_CONF"
    if [ -s "$TMP_CONF" ] && mv -f "$TMP_CONF" "$MODPATH/common/config.conf" 2>/dev/null; then
      ui_print "已保留原有配置"
    else
      rm -f "$TMP_CONF"
    fi
  fi
fi

load_config "$MODPATH/common/config.conf"
if [ "$ENABLE_UNLOCK_CN" = "1" ]; then
  ui_print "特性解锁：开启（会同时放开位置记录/Timeline）"
else
  ui_print "特性解锁：关闭（保留国行限制，位置不上报）"
fi

ui_print " "
ui_print "重启后生效；日志：$MODPATH/run.log"
ui_print "开关：$MODPATH/common/config.conf"
