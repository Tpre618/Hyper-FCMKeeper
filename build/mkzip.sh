#!/usr/bin/env bash
# 把模块目录打成可刷入的 zip（store 方式，不压缩；纯 bash，无 zip 依赖）
# 用法：bash build/mkzip.sh module dist/Hyper-FCMKeeper.zip
# 基于 1313mumu/gms-cn-fix 的 build/mkzip.sh（MIT）修改。

set -euo pipefail

SRC=${1:-module}
OUT=${2:-dist/Hyper-FCMKeeper.zip}

ROOT=$PWD
OUTDIR=$(dirname "$OUT")
[ "$OUTDIR" != "." ] && mkdir -p "$ROOT/$OUTDIR"
[ -f "$ROOT/$OUT" ] && rm -f "$ROOT/$OUT"
TMPIDX=$(mktemp "${TMPDIR:-/tmp}/hf_zip_index.XXXXXX")
trap 'rm -f "$TMPIDX"' EXIT

Y=$(date +%Y); M=$(date +%m); D=$(date +%d)
H=$(date +%H); MI=$(date +%M); S=$(date +%S)
DTIME=$(( (10#$H << 11) | (10#$MI << 5) | (10#$S / 2) ))
DDATE=$(( ((Y - 1980) << 9) | (10#$M << 5) | 10#$D ))

# 输出若干字节：参数为十进制小端序
bytes() { printf "$(printf '\\x%02x' "$@")"; }
le16() { bytes "$(( $1 & 255 ))" "$(( ($1 >> 8) & 255 ))"; }
le32() { bytes "$(( $1 & 255 ))" "$(( ($1 >> 8) & 255 ))" "$(( ($1 >> 16) & 255 ))" "$(( ($1 >> 24) & 255 ))"; }

[ -d "$ROOT/$SRC" ] || { echo "源目录不存在: $SRC" >&2; exit 1; }

LIST=$(cd "$ROOT/$SRC" && find . -type f | LC_ALL=C sort)
[ -n "$LIST" ] || { echo "源目录为空: $SRC" >&2; exit 1; }

cd "$ROOT/$SRC"

# ---------- 本地文件数据区 ----------
off=0
COUNT=0
while IFS= read -r raw; do
  [ -n "$raw" ] || continue
  f=${raw#./}
  # 拒绝换行以外的控制字符，避免破坏 zip 头（当前模块文件名均为 ASCII）
  size=$(wc -c < "$f" | tr -d ' \r\n')
  # CRC32 = gzip 尾部 8 字节的前 4 字节（小端），此处需要按空格分词
  # shellcheck disable=SC2046
  set -- $(gzip -c "$f" | tail -c 8 | od -An -tu1 | tr -s ' \n' '  ')
  crc=$(( $1 + $2 * 256 + $3 * 65536 + $4 * 16777216 ))
  nlen=${#f}

  {
    bytes 80 75 3 4          # PK\003\004
    le16 20                  # version needed 2.0
    le16 0x800               # flags: UTF-8 文件名标志位（ASCII 下同样兼容）
    le16 0                   # method: store
    le16 "$DTIME"
    le16 "$DDATE"
    le32 "$crc"
    le32 "$size"
    le32 "$size"
    le16 "$nlen"
    le16 0
    printf '%s' "$f"
    cat "$f"
  } >> "$ROOT/$OUT"

  case "$f" in
    *.sh|tools/fcm-wait|META-INF/com/google/android/update-binary) mode=$(( (0100755 << 16) )) ;;
    *) mode=$(( (0100644 << 16) )) ;;
  esac
  echo "$f|$crc|$size|$nlen|$off|$mode" >> "$TMPIDX"
  off=$(( off + 30 + nlen + size ))
  COUNT=$((COUNT + 1))
done <<< "$LIST"

# ---------- 中央目录 ----------
cd_off=$off
{
  while IFS='|' read -r f crc size nlen loff mode; do
    [ -n "$f" ] || continue
    bytes 80 75 1 2          # PK\001\002
    le16 790                 # version made by: Unix (3<<8) + 20
    le16 20                  # version needed
    le16 0x800               # flags: UTF-8
    le16 0                   # method: store
    le16 "$DTIME"
    le16 "$DDATE"
    le32 "$crc"
    le32 "$size"
    le32 "$size"
    le16 "$nlen"
    le16 0                   # extra len
    le16 0                   # comment len
    le16 0                   # disk start
    le16 0                   # internal attrs
    le32 "$mode"             # external attrs (unix mode)
    le32 "$loff"
    printf '%s' "$f"
  done < "$TMPIDX"
} >> "$ROOT/$OUT"

cd_size=$(( $(wc -c < "$ROOT/$OUT" | tr -d ' ') - cd_off ))

{
  bytes 80 75 5 6            # PK\005\006 (EOCD)
  le16 0
  le16 0
  le16 "$COUNT"
  le16 "$COUNT"
  le32 "$cd_size"
  le32 "$cd_off"
  le16 0
} >> "$ROOT/$OUT"

cd "$ROOT"
echo "已生成 $OUT（$COUNT 个文件，$(wc -c < "$ROOT/$OUT" | tr -d ' ') 字节）"
