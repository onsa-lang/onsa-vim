#!/bin/sh
# 要約版（primer/onsa-primer.md）のコードブロックを取り出し、本物の onsa で
# check・fmt --check・test を通るか確かめる（SPEC.md §9.2）。
#
# - ```onsa のブロックは、一つずつ単独のファイル（単一ファイルのパッケージ）として検査する。
# - 直前の行に `<!-- check: <パッケージ>/<経路> -->` の印があるブロック（```onsa か ```toml）は、
#   その経路に置いてパッケージとして検査する（複数のファイルにまたがる例のため）。
#   例: `<!-- check: fx/onsa.toml -->`、`<!-- check: fx/dsp/gain.onsa -->`
# - 印の無い ```toml と、```text などのブロックは検査しない。
#
# 使い方: ONSA=/path/to/onsa test/check_primer.sh [要約版のファイル]
# 終了コード: 0 = 全て通った、1 = 通らないブロックがある、2 = 使い方の誤り

set -u

ONSA=${ONSA:-onsa}
PRIMER=${1:-$(dirname "$0")/../primer/onsa-primer.md}

if ! command -v "$ONSA" >/dev/null 2>&1 && [ ! -x "$ONSA" ]; then
  echo "onsa が見つかりません: ${ONSA}（環境変数 ONSA で指定してください）" >&2
  exit 2
fi
if [ ! -f "$PRIMER" ]; then
  echo "要約版が見つかりません: ${PRIMER}" >&2
  exit 2
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/onsa_primer.XXXXXX") || exit 2
trap 'rm -rf "$WORK"' EXIT INT TERM
mkdir -p "$WORK/blocks" "$WORK/pkg"

# 単独のブロックは blocks/block_NNN.onsa に、印のあるブロックは pkg/<経路> に書き出す。
# index には「番号:行」、pkgindex には「パッケージ:行」を書く。
# 箇条書きの中のブロックのために、開きの行の字下げを各行から外す。
awk -v dir="$WORK" '
  !inb && /^[ \t]*<!-- check: [^ ]+ -->[ \t]*$/ {
    mark = $0
    sub(/^[ \t]*<!-- check: /, "", mark)
    sub(/ -->[ \t]*$/, "", mark)
    next
  }
  !inb && /^[ \t]*```(onsa|toml)[ \t]*$/ {
    match($0, /^[ \t]*/)
    indent = RLENGTH
    if (mark != "") {
      if (mark ~ /(^|\/)\.\.(\/|$)/ || mark ~ /^\//) {
        printf "error:%d:%s\n", NR, mark > (dir "/errors")
        f = "/dev/null"
      } else {
        f = dir "/pkg/" mark
        d = f
        sub(/\/[^\/]*$/, "", d)
        system("mkdir -p \"" d "\"")
        pkg = mark
        sub(/\/.*$/, "", pkg)
        printf "%s:%d\n", pkg, NR > (dir "/pkgindex")
      }
      mark = ""
    } else if ($0 ~ /```onsa/) {
      n++
      f = sprintf("%s/blocks/block_%03d.onsa", dir, n)
      printf "%d:%d\n", n, NR > (dir "/index")
    } else {
      f = "/dev/null"
    }
    printf "" > f
    inb = 1
    next
  }
  inb && /^[ \t]*```[ \t]*$/ { inb = 0; close(f); next }
  inb { print substr($0, indent + 1) > f }
  !inb && !/^[ \t]*$/ { mark = "" }
' "$PRIMER"

total=0
failed=0

report() { # $1 = 場所, $2 = コマンド, $3 = 終了コード, $4 = 出力
  echo "NG: ${1}（onsa ${2}、終了コード ${3}）"
  printf '%s\n' "$4" | sed 's/^/    /'
  failed=$((failed + 1))
}

if [ -f "$WORK/errors" ]; then
  while IFS=: read -r _ line mark; do
    echo "NG: ${PRIMER}:${line}（印の経路が不正: ${mark}）"
    failed=$((failed + 1))
  done < "$WORK/errors"
fi

# 単独のブロック
if [ -f "$WORK/index" ]; then
  while IFS=: read -r n line; do
    file=$(printf '%s/blocks/block_%03d.onsa' "$WORK" "$n")
    total=$((total + 1))
    for cmd in "check" "fmt --check" "test"; do
      # shellcheck disable=SC2086
      out=$("$ONSA" $cmd "$file" 2>&1)
      code=$?
      if [ "$code" -ne 0 ]; then
        report "${PRIMER}:${line}" "$cmd" "$code" "$out"
        break
      fi
    done
  done < "$WORK/index"
fi

# 印でまとめたパッケージ（パッケージごとに一度、最初のブロックの行で報告する）
if [ -f "$WORK/pkgindex" ]; then
  for pkg in $(cut -d: -f1 "$WORK/pkgindex" | sort -u); do
    line=$(grep "^${pkg}:" "$WORK/pkgindex" | head -1 | cut -d: -f2)
    root="$WORK/pkg/$pkg"
    total=$((total + 1))
    where="${PRIMER}:${line}（パッケージ ${pkg}）"
    if [ ! -f "$root/onsa.toml" ]; then
      echo "NG: ${where}: onsa.toml の印のあるブロックがありません"
      failed=$((failed + 1))
      continue
    fi
    out=$("$ONSA" check "$root" 2>&1); code=$?
    if [ "$code" -ne 0 ]; then report "$where" "check" "$code" "$out"; continue; fi
    files=$(find "$root" -name '*.onsa' | sort)
    # shellcheck disable=SC2086
    out=$("$ONSA" fmt --check $files 2>&1); code=$?
    if [ "$code" -ne 0 ]; then report "$where" "fmt --check" "$code" "$out"; continue; fi
    out=$("$ONSA" test "$root" 2>&1); code=$?
    if [ "$code" -ne 0 ]; then report "$where" "test" "$code" "$out"; continue; fi
  done
fi

echo "$total blocks, $failed failed"
[ "$failed" -eq 0 ]
