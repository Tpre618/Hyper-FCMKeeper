#!/system/bin/sh
# 模块自测（root 或普通 shell 都能跑，不写系统）
# 用法：sh /data/adb/modules/gms_cn_complete/tools/selftest.sh

# shellcheck disable=SC2034 # 测试变量供 source 进来的 lib.sh 全局读取
MODDIR=$(cd "${0%/*}/.." && pwd)
. "$MODDIR/common/lib.sh"
log() { echo "   [log] $*"; }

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
           *) ;;
         esac ;;
  esac
}

MILLET_RETRY=0
MILLET_RETRY_SLEEP=0

echo "=== load_config 数值与包名兜底 ==="
CFGTMP=${TMPDIR:-/tmp}/hf_config_test.$$
cat > "$CFGTMP" <<'EOF'
POLL_SEC="abc"
RECONNECT_AFTER_SEC=-5
UNSTOP_FALLBACK_SEC=foo
ENABLE_MILLET=maybe
WAKE_PACKAGES="org.telegram.messenger bad;evil good.pkg good.pkg 中文包名"
EOF
load_config "$CFGTMP"
rm -f "$CFGTMP"
check "POLL_SEC 非数字回退 5" "5" "$POLL_SEC"
check "RECONNECT_AFTER_SEC 非法回退 90" "90" "$RECONNECT_AFTER_SEC"
check "UNSTOP_FALLBACK_SEC 非法回退 600" "600" "$UNSTOP_FALLBACK_SEC"
check "开关非 1 归为 0" "0" "$ENABLE_MILLET"
check "WAKE_PACKAGES 去重并过滤非法包名" "org.telegram.messenger good.pkg" "$WAKE_PACKAGES"

echo "=== ensure_millet ==="
MILLET_VAL="com.android.vending, com.example.testapp"; ensure_millet
check "保留原有条目并追加" "com.android.vending, com.example.testapp, com.google.android.gms" "$MILLET_VAL"
MILLET_VAL=""; ensure_millet
check "空值直接写 GMS" "com.google.android.gms" "$MILLET_VAL"
MILLET_VAL="null"; ensure_millet
check "null 视为空" "com.google.android.gms" "$MILLET_VAL"
MILLET_VAL="com.android.vending, com.google.android.gms"; ensure_millet
check "已存在不重复写" "com.android.vending, com.google.android.gms" "$MILLET_VAL"
MILLET_FLAG=${TMPDIR:-/tmp}/gmscn_millet_empty_once.$$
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

echo "=== aurogon_merge / ensure_aurogon（托管段协议）==="
M="$AUROGON_MARKER"
T1="broadcastctrl:true#$M#org.telegram.messenger/$FCM_ACTION"
T2="broadcastctrl:true#$M#org.telegram.messenger/$FCM_ACTION#com.google.android.youtube/$FCM_ACTION"

check "空值写入托管段" "$T1" "$(aurogon_merge '' 'org.telegram.messenger')"
check "其它段保留且托管段合并去重" "other:true;$T1" "$(aurogon_merge "other:true" 'org.telegram.messenger')"
check "多个目标包写入同一段" "$T2" "$(aurogon_merge '' 'org.telegram.messenger com.google.android.youtube')"
check "重复运行结果幂等" "$T2" "$(aurogon_merge "$T2" 'org.telegram.messenger com.google.android.youtube')"
check "替换旧托管段不叠加" "$T1" "$(aurogon_merge "$T2" 'org.telegram.messenger')"

# 云端已有同包其它 action：追加 c2dm 而非覆盖
got=$(aurogon_merge "broadcastctrl:true#com.foo/custom.action" 'com.foo')
check "base 段其它 action 不动且托管段用逗号追加" "broadcastctrl:true#com.foo/custom.action;broadcastctrl:true#$M#com.foo/custom.action,$FCM_ACTION" "$got"

# base 段已放行目标包：不重复写、不生成空托管段
check "base 已放行 c2dm 不重复追加" "broadcastctrl:true#com.foo/$FCM_ACTION" "$(aurogon_merge "broadcastctrl:true#com.foo/$FCM_ACTION" 'com.foo')"
check "base 为 ALL 不重复追加" "broadcastctrl:true#com.foo/ALL" "$(aurogon_merge 'broadcastctrl:true#com.foo/ALL' 'com.foo')"

# broadcastctrl:false 处理
check "云端 broadcastctrl:false 时不写模块规则" "broadcastctrl:false" "$(aurogon_merge 'broadcastctrl:false' 'org.telegram.messenger')"
check "旧托管段在后也不掩盖云端 false（先 false 后托管段被移除）" "broadcastctrl:false" "$(aurogon_merge "broadcastctrl:false;$T1" 'org.telegram.messenger')"
check "末段 true 覆盖前段 false 时按有效开关处理" "broadcastctrl:false;broadcastctrl:true;broadcastctrl:true#$M#org.telegram.messenger/$FCM_ACTION" "$(aurogon_merge 'broadcastctrl:false;broadcastctrl:true' 'org.telegram.messenger')"

# 清理本模块规则时保留云端段和其它段
check "WAKE_PACKAGES 为空只移除本模块段" "other:true" "$(aurogon_merge "other:true;$T1" '')"
check "仅剩本模块段时返回空（删除 key）" "" "$(aurogon_merge "$T1" '')"
check "同段若意外混入其它 token，保留非托管 token" "broadcastctrl:true#com.other/$FCM_ACTION" "$(aurogon_merge "broadcastctrl:true#com.other/$FCM_ACTION;$T1" '')"

WAKE_PACKAGES="org.telegram.messenger"
AUROGON_VAL=""
ensure_aurogon
check "ensure_aurogon 写入设置" "$T1" "$AUROGON_VAL"
clear_aurogon
check "clear_aurogon 清空设置" "" "$AUROGON_VAL"

echo "=== ensure_game（夜间豁免）==="
GAME_VAL=""; ensure_game
check "空值" "com.google.android.gms_" "$GAME_VAL"
GAME_VAL="com.tencent.tmgp_a"; ensure_game
check "保留其它包名" "com.tencent.tmgp_a_com.google.android.gms_" "$GAME_VAL"
GAME_VAL="com.tencent.tmgp_a_com.google.android.gms_"; ensure_game
check "已存在不重复写" "com.tencent.tmgp_a_com.google.android.gms_" "$GAME_VAL"

echo "=== fcm_up（/proc/net/tcp 解析）==="
TF=${TMPDIR:-/tmp}/gmscn_net_sample.$$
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

echo "=== GMS mtalk 443 备用连接 ==="
probe_mtalk() {
  printf '    connected=%s,port=%s\n    Is client connected: %s\n' "$1" "$2" "$3" | parse_mtalk_443
}
probe_mtalk alt2-mtalk.google.com/192.0.2.1 443 true; check "备用端点在线" 0 "$?"
probe_mtalk mtalk.google.com 443 false; check "客户端离线" 1 "$?"
probe_mtalk example.org 443 true; check "普通 HTTPS" 1 "$?"
probe_mtalk mtalk.google.com 4430 true; check "端口精确匹配" 1 "$?"

echo "=== strip_cn_features（改写与 XML 校验）==="
XT=${TMPDIR:-/tmp}/hf_xml_test.$$
mkdir -p "$XT"
cat > "$XT/a.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <feature name="cn.google.services" />
    <permission name="android.permission.TEST"
        label="test">
        <group gid="net" />
    </permission>
    <feature name="cn.google.services.location"
        required="false" />
    <permission name="com.google.services_updater.READ" />
</permissions>
EOF
if strip_cn_features "$XT/a.xml" "$XT/a.out"; then
  check "跨行限制标签被整块删除" "0" "$(grep -c -e 'cn\.google\.services' -e 'services_updater' "$XT/a.out")"
  check "跨行普通标签保留完整" "1" "$(grep -c 'group gid=' "$XT/a.out")"
  check "根节点闭合完整" "1" "$(grep -c '</permissions>' "$XT/a.out")"
else
  check "正常 XML 通过 strip_cn_features" "0" "1"
fi

printf 'not xml cn.google.services\n' > "$XT/bad.xml"
strip_cn_features "$XT/bad.xml" "$XT/bad.out"
check "非 XML 被拒绝（返回非 0）" "1" "$?"

cat > "$XT/unclosed.xml" <<'EOF'
<permissions>
  <feature name="cn.google.services" />
EOF
strip_cn_features "$XT/unclosed.xml" "$XT/unclosed.out"
check "缺少闭合标签被拒绝" "1" "$?"
rm -rf "$XT"

echo "=== 真机权限文件改写试跑（不落盘）==="
for f in $CN_TARGET_FILES; do
  [ -f "$f" ] || continue
  if grep -q -e 'cn\.google\.services' -e 'services_updater' "$f" 2>/dev/null; then
    OT=${TMPDIR:-/tmp}/hf_cn_real.$$
    if strip_cn_features "$f" "$OT"; then
      pass=$((pass+1)); echo "PASS  $f 改写后合法且无残留限制"
    else
      fail=$((fail+1)); echo "FAIL  $f 改写失败或校验未通过"
    fi
    rm -f "$OT"
  else
    pass=$((pass+1)); echo "PASS  $f 已不含限制行"
  fi
done

echo
echo "结果：$pass 通过，$fail 失败"
[ "$fail" -eq 0 ] || exit 1
