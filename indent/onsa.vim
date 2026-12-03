vim9script noclear
# Onsa の字下げ（SPEC.md §5.3）。
#
# `onsa fmt` の正規形（onsalang の spec/tools.md §3.2）に近い字下げを付ける簡易な
# もの。正確な整形は :Onsa fmt に任せる。
#
# - 囲みの中身は基準の行より 1 段深く、閉じ括弧は基準の行にそろえる。基準の行は、
#   `(` と `[` では開き括弧の行、`{` ではそれを持つ形（`if`・`fn`・struct
#   リテラルなど）が始まる行。
# - 開き括弧の後に同じ行で要素が続く並び（継続形）は、最初の要素の桁にそろえる。
# - 継続した行（前の行の末尾が二項演算子・範囲の記号・`=`・`->`・`=>`、または
#   行が `.` か `uses` で始まる）は、その文・要素の始まりの行より 1 段深くする。
#   継続が重なっても段は重ねない。
# - 属性だけの行の次の行は段を足さない。
# - コメントだけの行は次のコードの行にそろえる。
# - コメント・文字列・文字の中の括弧は構文の強調グループで判定して数えない。
#
# 閉じていない括弧を後ろへ探すとき、字下げする行より上の行は正しく字下げされて
# いるとみなし、0 桁で始まる項目の行（`fn`・`impl`・`@export` など）か 0 桁の `}`
# だけの行で探索を打ち切る（長いファイルで gg=G が遅くならないように）。

if exists('b:did_indent')
  finish
endif
b:did_indent = 1

setlocal indentexpr=GetOnsaIndent()
setlocal indentkeys=0{,0},0),0],!^F,o,O,0.,0=...,0=uses
setlocal autoindent nolisp nosmartindent nocindent

b:undo_indent = 'setlocal indentexpr< indentkeys< autoindent< lisp< smartindent< cindent<'

if exists('*GetOnsaIndent')
  finish
endif

# 括弧を数えない強調グループ
const SKIP_GROUPS = '^onsa\%(String\|Character\|Comment\|DocComment\|Todo\|Escape\|EscapeError\|Interpolation\|BlockCommentError\)$'
# 次の行へ継続する行の末尾（コメントを除いたもの）
const CONT_END = '\%([-+*/%<>&|^!=]\|\%(^\|\s\)\%(as\|at\)\)$'
# 前の行に継続する行の頭（メソッドの連鎖、効果行）
# （打っている途中の `.` だけの行も含む。`...` は struct リテラルの残りで継続でない）
const CONT_START = '^\s*\%(\.\%(\h\|\d\|(\|$\)\|uses\>\)'
# 属性だけの行（`@export`、`@param(…)`）
const ATTR_LINE = '^\s*@\h\w*\%(([^()]*\%(([^()]*)[^()]*\)*)\)\=$'
# `{` の前が struct リテラルの型の名前（`let p = Point {`、`Ring::[F32, 4] {`）
const STRUCT_LIT = '\%(^\|[-+*/%<&|^!=(,[]\|\<return\)\s*\%(\h\w*\.\)*\u\w*\%(\%(::\)\=\[.*\]\)\=\s*$'
# 行の頭（0 桁）がトップレベルにある行と、その後がトップレベルになる行（探索の打ち切り）
const TOP_ITEM = '^\%(\%(\%(pub\|priv\|rt\|blocking\|unsafe\|target\)\s\+\)*\%(fn\|flow\|struct\|enum\|trait\|impl\|effect\|handler\|extern\|target\|test\|type\|const\|use\)\>\|@\)'
const TOP_CLOSE = '^}[)\]]*\s*\%(//.*\)\=$'
# `{` を持つ形の始まりの行（ここより前へ継続をたどらない）
const FORM_START = '^\s*\%(\%(pub\|priv\|rt\|blocking\|unsafe\|target\)\s\+\)*\%(fn\|flow\|struct\|enum\|trait\|impl\|effect\|handler\|extern\|target\|test\|if\|while\|for\|match\|par\|handle\|unsafe\|let\|var\|const\|type\|return\|use\)\>'

# 字下げの済んだ行の最後（字下げする行の前の行）。探索の打ち切りに使う。
var trusted = 0

def GetOnsaIndent(): number
  trusted = v:lnum - 1
  ResetSyntaxState()
  return LineIndent(v:lnum)
enddef

# synID() は、前と同じ行を前より後ろの桁で調べるとき、バッファが変わっていても
# 前の解析の状態を使い続ける（`=` で範囲を字下げする途中は、字下げを変えた行の
# 強調グループを古い桁で答える）。違う二つの行を調べて、解析をやり直させる。
def ResetSyntaxState()
  synID(1, 1, 0)
  if line('$') > 1
    synID(2, 1, 0)
  endif
enddef

def LineIndent(lnum: number): number
  const text = trim(getline(lnum))
  if text =~ '^//'
    # コメントだけの行は次のコードの行にそろえる（閉じ括弧の前なら中身の段）
    const next = NextCode(lnum)
    if next > 0 && getline(next) !~ '^\s*[)}\]]'
      return LineIndent(next)
    endif
  endif

  const prev = PrevCode(lnum)
  if prev == 0
    return 0
  endif

  # 閉じ括弧で始まる行は、対応する開き括弧の基準の行にそろえる
  if text =~ '^[)}\]]'
    const open = OpenerBefore(lnum, indent(lnum) + 1)
    if open[0] == 0
      return max([indent(prev) - shiftwidth(), 0])
    endif
    return BaseIndent(open)
  endif

  const prevcode = CodePart(prev)
  if prevcode =~ ATTR_LINE
    return indent(prev)
  endif

  const open = OpenerBefore(lnum, 1)

  # 継続した行は、その文・要素の始まりの行より 1 段深くする
  if prevcode =~ CONT_END || text =~ CONT_START
    return indent(StatementStart(prev, open, true, false)) + shiftwidth()
  endif

  if open[0] == 0
    return 0
  endif

  # 継続形の並び: 開き括弧の後に同じ行で続く最初の要素の桁
  const oline = getline(open[0])
  const rest = strpart(oline, open[1])
  const first = match(rest, '\S')
  if first >= 0 && strpart(rest, first, 2) != '//'
    return strchars(strpart(oline, 0, open[1] + first))
  endif

  return BaseIndent(open) + shiftwidth()
enddef

# 開き括弧の基準の行の字下げ
def BaseIndent(open: list<number>): number
  const line = getline(open[0])
  if strpart(line, open[1] - 1, 1) != '{'
    return indent(open[0])
  endif
  const before = strpart(line, 0, open[1] - 1)
  # 効果行 `uses {` と `use a.{` の並びは開き括弧の行
  if before =~ '\%(\<uses\|\.\)\s*$'
    return indent(open[0])
  endif
  const walk = before !~ STRUCT_LIT
  return indent(StatementStart(open[0], OpenerBefore(open[0], open[1]), walk, true))
enddef

# lnum を含む文（または要素、形）の始まりの行。target は lnum の位置を囲む開き
# 括弧で、それより内側で始まる括弧の中にある行は、その開き括弧の行へさかのぼる。
# walk が真なら継続した行をさかのぼる。kwstop が真なら、形の始まりのキーワードで
# 始まる行でさかのぼるのを止める。
def StatementStart(lnum: number, target: list<number>, walk: bool, kwstop: bool): number
  var l = lnum
  while true
    const inner = OpenerBefore(l, 1)
    if inner[0] > target[0] || (inner[0] == target[0] && inner[1] > target[1])
      l = inner[0]
      continue
    endif
    if !walk || (kwstop && getline(l) =~ FORM_START)
      break
    endif
    const pl = PrevCode(l)
    if pl > 0 && (getline(l) =~ CONT_START || CodePart(pl) =~ CONT_END)
      l = pl
      continue
    endif
    break
  endwhile
  return l
enddef

# (lnum, col) より前にあって閉じていない、最も内側の開き括弧の位置（無ければ [0, 0]）
def OpenerBefore(lnum: number, col: number): list<number>
  cursor(lnum, col)
  return searchpairpos('[[({]', '', '[])}]', 'bnW', SkipBracket, TopLine(lnum))
enddef

# 探索を打ち切る行。字下げの済んだ行のうち、0 桁で項目が始まる行（その行の頭は
# トップレベル）か、0 桁の `}` だけの行（その後はトップレベル）。字下げの済んだ
# 行が正しく字下げされている前提で、ファイルの頭まで探すのを避ける。
def TopLine(lnum: number): number
  var l = min([lnum, trusted])
  while l > 1
    const line = getline(l)
    if line =~ TOP_ITEM || (l < lnum && line =~ TOP_CLOSE)
      return l
    endif
    l -= 1
  endwhile
  return 1
enddef

# コメント・文字列・文字の中の括弧を飛ばす
def SkipBracket(): bool
  if getline('.') !~ '["''/]'
    return false
  endif
  return synIDattr(synID(line('.'), col('.'), 1), 'name') =~ SKIP_GROUPS
enddef

# 行の末尾のコメントと空白を除いたもの
def CodePart(lnum: number): string
  const line = getline(lnum)
  var idx = stridx(line, '//')
  while idx >= 0
    const before = strpart(line, 0, idx)
    if before !~ '["'']' || synIDattr(synID(lnum, idx + 1, 1), 'name') =~ 'Comment$'
      return substitute(before, '\s\+$', '', '')
    endif
    idx = stridx(line, '//', idx + 2)
  endwhile
  return substitute(line, '\s\+$', '', '')
enddef

# 空行とコメントだけの行を飛ばした前のコードの行（無ければ 0）
def PrevCode(lnum: number): number
  var l = prevnonblank(lnum - 1)
  while l > 0 && getline(l) =~ '^\s*//'
    l = prevnonblank(l - 1)
  endwhile
  return l
enddef

# 空行とコメントだけの行を飛ばした次のコードの行（無ければ 0）
def NextCode(lnum: number): number
  var l = nextnonblank(lnum + 1)
  while l > 0 && getline(l) =~ '^\s*//'
    l = nextnonblank(l + 1)
  endwhile
  return l
enddef
