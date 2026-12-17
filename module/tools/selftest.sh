#!/system/bin/sh
# 模块自测（root 或普通 shell 都能跑，不写系统）
# 用法：sh /data/adb/modules/gms_cn_complete/tools/selftest.sh

MODDIR=$(cd "${0%/*}/.." && pwd)
. "$MODDIR/common/lib.sh"
log() { echo "   [log] $*"; }
GMS=com.google.android.gms

pass=0; fail=0
check() {
  if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "PASS  $1"
  else fail=$((fail+1)); echo "FAIL  $1"; echo "   期望: [$2]"; echo "   实际: [$3]"; fi
}

settings() {
  case "$3" in
    get) case "$5" in
           MILLET_NO_RESTRICT_APP)
             if [ -n "${MILLET_EMPTY_ONCE_FILE:-}" ] && [ -f "$MILLET_EMPTY_ONCE_FILE" ]; then
               rm -f "$MILLET_EMPTY_ONCE_FILE"
               echo ""
             else
               echo "$MILLET_VAL"
             fi ;;
           com.miui.game.allowlist) echo "$GAME_VAL" ;;
           aurogon_enable) echo "$AUROGON_VAL" ;;
         esac ;;
    put) case "$5" in
           MILLET_NO_RESTRICT_APP) MILLET_VAL="$6" ;;
           com.miui.game.allowlist) GAME_VAL="$6" ;;
           aurogon_enable) AUROGON_VAL="$6" ;;
         esac ;;
    delete) case "$5" in
           aurogon_enable) AUROGON_VAL="" ;;
         esac ;;
  esac
}

MILLET_RETRY=0
MILLET_RETRY_SLEEP=0

echo "=== ensure_millet ==="
MILLET_VAL="com.android.vending, com.example.testapp"; ensure_millet
check "保留原有条目并追加" "com.android.vending, com.example.testapp, com.google.android.gms" "$MILLET_VAL"
MILLET_VAL=""; ensure_millet
check "空值直接写 GMS" "com.google.android.gms" "$MILLET_VAL"
MILLET_VAL="null"; ensure_millet
check "null 视为空" "com.google.android.gms" "$MILLET_VAL"
MILLET_VAL="com.android.vending, com.google.android.gms"; ensure_millet
check "已存在不重复写" "com.android.vending, com.google.android.gms" "$MILLET_VAL"
MILLET_FLAG=${TMPDIR:-/data/local/tmp}/gmscn_millet_empty_once
: > "$MILLET_FLAG" 2>/dev/null
if [ -f "$MILLET_FLAG" ]; then
  MILLET_EMPTY_ONCE_FILE="$MILLET_FLAG"
  MILLET_VAL="com.android.vending"; MILLET_RETRY=1; ensure_millet
  check "首次空读后重试保留原列表" "com.android.vending, com.google.android.gms" "$MILLET_VAL"
  rm -f "$MILLET_FLAG"
  MILLET_EMPTY_ONCE_FILE=""
else
  echo "SKIP  无法创建临时标记文件"
fi
MILLET_RETRY=0

echo "=== ensure_aurogon ==="
WAKE_PACKAGES="org.telegram.messenger"
AUROGON_VAL=""
ensure_aurogon
check "空值写入规则" "broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE" "$AUROGON_VAL"
ensure_aurogon
check "已是最新不重复写" "broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE" "$AUROGON_VAL"
WAKE_PACKAGES="org.telegram.messenger com.google.android.youtube"
ensure_aurogon
check "更新目标列表" "broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE#com.google.android.youtube/com.google.android.c2dm.intent.RECEIVE" "$AUROGON_VAL"
WAKE_PACKAGES="org.telegram.messenger"
AUROGON_VAL="broadcastctrl:false"
ensure_aurogon
check "尊重 broadcastctrl:false" "broadcastctrl:false" "$AUROGON_VAL"
AUROGON_VAL="broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#old.pkg/com.google.android.c2dm.intent.RECEIVE"
ensure_aurogon
check "替换本模块旧规则" "broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE" "$AUROGON_VAL"
AUROGON_VAL="other:true;broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE"
ensure_aurogon
check "保留其它段" "other:true;broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE" "$AUROGON_VAL"
AUROGON_VAL="broadcastctrl:false;broadcastctrl:true"
ensure_aurogon
check "末段 true 时允许写入" "broadcastctrl:false;broadcastctrl:true;broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE" "$AUROGON_VAL"
WAKE_PACKAGES=""
AUROGON_VAL="other:true;broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE"
ensure_aurogon
check "WAKE_PACKAGES 为空时移除本模块段" "other:true" "$AUROGON_VAL"
AUROGON_VAL="broadcastctrl:true#gms_cn_complete/__MIUI_POWERKEEPER_AUROGON_V1__#org.telegram.messenger/com.google.android.c2dm.intent.RECEIVE"
ensure_aurogon
check "仅剩本模块段时删除设置" "" "$AUROGON_VAL"

echo "=== ensure_game（夜间豁免）==="
GAME_VAL=""; ensure_game
check "空值" "com.google.android.gms_" "$GAME_VAL"
GAME_VAL="com.tencent.tmgp_a"; ensure_game
check "保留其它包名" "com.tencent.tmgp_a_com.google.android.gms_" "$GAME_VAL"
GAME_VAL="com.tencent.tmgp_a_com.google.android.gms_"; ensure_game
check "已存在不重复写" "com.tencent.tmgp_a_com.google.android.gms_" "$GAME_VAL"

echo "=== fcm_up（/proc/net/tcp 解析）==="
TF=${TMPDIR:-/data/local/tmp}/gmscn_net_sample
{
  echo "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode"
  echo "   0: 0100007F:9F4C 8EFA0000:146C 01 00000000:00000000 00:00000000 00000000 10123 0 1"
  echo "   1: 0100007F:9F4D 8EFA0000:9000 01 00000000:00000000 00:00000000 00000000 10999 0 2"
} > "$TF" 2>/dev/null
if [ -f "$TF" ]; then
  NETFILES="$TF"
  fcm_up 10123; check "命中 5228 且 uid 匹配" "0" "$?"
  fcm_up 10999; check "uid 不匹配应判否" "1" "$?"
  fcm_up ""; check "空 uid 兜底" "0" "$?"
  check "连接计数" "1" "$(fcm_conn_count 10123)"
  rm -f "$TF"
else
  echo "SKIP  无法写临时文件"
fi

echo "=== 特性解锁的 sed 改写（对真机文件试跑，不落盘）==="
for f in /product/etc/permissions/cn.google.services.xml /odm/etc/permissions/com.gnss.bds_preference.xml; do
  [ -f "$f" ] || continue
  if grep -q 'cn\.google\.services' "$f" 2>/dev/null; then
    out=$(sed -e '/cn\.google\.services/d' -e '/services_updater/d' "$f")
    check "$f 改写后不再有限制行" "0" "$(echo "$out" | grep -c 'cn\.google\.services')"
    check "$f 改写后仍是合法 permissions 块" "1" "$(echo "$out" | grep -c '<permissions>')"
  else
    echo "PASS  $f 已经不含限制行（说明模块已生效）"
    pass=$((pass+1))
  fi
done

echo
echo "结果：$pass 通过，$fail 失败"
[ "$fail" -eq 0 ] || exit 1
