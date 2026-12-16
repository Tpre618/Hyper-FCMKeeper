#!/system/bin/sh
# 开机早期（system_server 起来之前）执行：把国行特性声明文件换成去限制版本。
# 只用 mount -o bind，不修改任何分区内容，卸载模块重启即恢复。

MODDIR=${0%/*}
. "$MODDIR/common/config.conf" 2>/dev/null

LOG="$MODDIR/run.log"
log() { echo "$(date '+%m-%d %H:%M:%S') [pf] $*" >>"$LOG"; }

[ "$ENABLE_UNLOCK_CN" = "1" ] || { log "ENABLE_UNLOCK_CN=0，跳过特性解锁"; exit 0; }

OVL="$MODDIR/overlay"
mkdir -p "$OVL"

# 已知声明 cn.google.services 的文件位置（多分区，逐个探测）
TARGETS="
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

n=0
for src in $TARGETS; do
  [ -f "$src" ] || continue
  # 只处理真正含限制声明的文件
  grep -q -e 'cn\.google\.services' -e 'services_updater' "$src" 2>/dev/null || continue

  name=$(echo "$src" | tr '/' '_')
  out="$OVL/$name"
  sed -e '/cn\.google\.services/d' -e '/services_updater/d' "$src" >"$out" 2>/dev/null || continue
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
