vim9script
# Onsa のシンタックスハイライト（SPEC.md §6）。
#
# 言語仕様 Draft 0.3 の §2（字句）と onsa 0.1.0 に合わせる。キーワードの一覧は
# onsalang の spec/02-lexical.md §2.2 から写した。
#
# 優先の規則（Vim の構文）: 先に始まる項目が勝つ。同じ位置で始まる match と
# region は後に定義したものが勝ち、keyword はそれらより強い。そのため、
# 1. 低いもの（数の綴りの誤り、字面による型、演算子）を先に、コメントと文字列を
#    最後に定義する（`//` の `/` を演算子にしない、など）。
# 2. `.` から始まるメンバの名前（onsaMember）を一つの項目にして、`s.clock` の
#    `clock`・`d.delay` の `delay`・`t.0` の `0` をキーワードや数にしない。
#    修飾子（`.when~(`）、flow の呼び出し（`.resonator~(`）、型と定数の名前
#    （`Shape.Circle`、`F32.PI`）だけを中に入れる。

if exists('b:current_syntax')
  finish
endif

const by_case = get(g:, 'onsa_highlight_types_by_case', 1)
const operators = get(g:, 'onsa_highlight_operators', 1)
const fold = get(g:, 'onsa_fold', 0)

syntax case match
syntax iskeyword @,48-57,_

# ---------------------------------------------------------------------------
# 低い優先のもの

# 数のトークンは数字で始まる英字・数字・`_` の最長の並び（仕様 §2.4）。接尾辞の
# 付いた `1u8` なども数として表示し、誤りの判定はコンパイラに任せる（§6.1）。
syntax match onsaNumber /\.\@1<!\<\d\w*/

# 字面による型と定数（§6.3）。英小文字を含むか 1 字なら型、含まず 2 字以上なら定数。
if by_case
  syntax match onsaType /\<\u\>/
  syntax match onsaType /\<\u\w*\l\w*\>/
  syntax match onsaConstant /\<\u[A-Z0-9_]\+\>/
endif

# 演算子。複数の字のものを先に並べる（Vim の `\|` は最初に合うものを選ぶ）。
if operators
  syntax match onsaOperator /\.\.[<=]\|->\|=>\|[-+*][%|]\|==\|!=\|<=\|>=\|<<\|>>\|&&\|||\|[-+*/%<>&|^!=]/
endif

# ---------------------------------------------------------------------------
# 数（§6.3）。`.` の直後の数字はタプルの添字なので数にしない。

syntax match onsaNumber /\.\@1<!\<\d[0-9_]*\>/
syntax match onsaNumber /\.\@1<!\<0[xX][0-9A-Fa-f_]\+\>/
syntax match onsaNumber /\.\@1<!\<0[bB][01_]\+\>/
syntax match onsaFloat /\.\@1<!\<\d[0-9_]*\.\d[0-9_]*\%([eE][+-]\=[0-9_]*\d[0-9_]*\)\=\>/
syntax match onsaFloat /\.\@1<!\<\d[0-9_]*[eE][+-]\=[0-9_]*\d[0-9_]*\>/

# ---------------------------------------------------------------------------
# 名前と印

# flow の呼び出し先（`saw~(f0)` の `saw`）。`prev~(` などの組込みはキーワードが勝つ。
syntax match onsaFlowCall /\<\h\w*\ze\~(/

# インスタンスの修飾子（`.when~(c)`、`.reset_if~(r)`、`.down~(N)`、`.up~(N)`）。
# メンバの名前の中にだけ現れる。
syntax match onsaFlowModifier /\.\@1<=\%(when\|reset_if\|down\|up\)\ze\~(/ contained

# メンバの名前（フィールド、メソッド、修飾、タプルの添字）。自身は強調しない。
syntax match onsaMember /\.\%(\h\w*\|\d\+\)/ transparent
      \ contains=onsaFlowCall,onsaFlowModifier,onsaType,onsaConstant,onsaBuiltinType,onsaEffectName

# 状態を持つ呼び出しの印（`saw~(f0)`、`if~`、`match~`、`par~`）
syntax match onsaTilde /\w\@1<=\~/
# レシーバを変える呼び出しの印（`buf.push!(x)`、`t.put_float::[F64]!(1.5, 2)`）
syntax match onsaMutMark /\%(\w\|]\)\@1<=!\ze(/
# 帰還の参照（`prev~(^y)`）。二項の `^` と分けるため、被演算子の直後を除く。
syntax match onsaFeedback /\%(\w\|)\|]\)\@1<!\^\h\w*/

# 属性（`@param`、`@export`）。`@` の後に空白のある `k @ LIMIT` は属性でない。
syntax match onsaAttribute /@[a-z][a-z0-9_]*/

# 関数・flow の宣言の名前（`fn wrap01`、`flow voice`）。無名関数の `fn(` は除く。
syntax match onsaFuncName /\h\w*/ contained
# `at sample` などのクロック（`at (sample / 4)` の派生クロックも）
syntax match onsaClock /\<\%(sample\|block\|init\|event\)\>/ contained
syntax match onsaClockParen /(\s*\%(sample\|block\|init\|event\)\>/ contained transparent contains=onsaClock
# `extern "C" lib "m"` の `lib`（extern の見出しの中だけの文脈の語）
syntax match onsaKeyword /\<lib\>\%(\<extern\s\+"[^"]*"\s*lib\)\@80<=/

# ---------------------------------------------------------------------------
# キーワード（仕様 §2.2）

syntax keyword onsaKeyword fn flow nextgroup=onsaFuncName skipwhite
syntax keyword onsaKeyword at nextgroup=onsaClock,onsaClockParen skipwhite
syntax keyword onsaKeyword struct enum trait impl effect handler extern target test type const let var use
syntax keyword onsaKeyword as par assert
syntax keyword onsaConditional if else match
syntax keyword onsaRepeat for in while
syntax keyword onsaStatement break continue return
syntax keyword onsaStorageClass pub priv rt inout move unsafe blocking
syntax keyword onsaEffectKeyword uses with handle
syntax keyword onsaSelf self Self
syntax keyword onsaBoolean true false
syntax keyword onsaReserved clock ser static
syntax keyword onsaBuiltinType I8 I16 I32 I64 U8 U16 U32 U64 F32 F64 Bool Char Str Bytes
syntax keyword onsaBuiltinType Array Map Set Buf Span Ptr FixedStr Option Result
syntax keyword onsaEffectName Fs Stdout Stdin Clock Random Log Alloc Block
syntax keyword onsaVariant Some None Ok Err
syntax keyword onsaBuiltinFlow prev delay vdelay sample_rate sample_tick
syntax keyword onsaUnderscore _

# ---------------------------------------------------------------------------
# 文字列と文字（§6.3）

# 不正なエスケープ（閉じた一覧に無いもの）を先に、正しいものを後に定義する。
syntax match onsaEscapeError /\\.\=/ contained
syntax match onsaEscapeError /\\u{[^}"']*}\=/ contained
syntax match onsaEscape /\\[ntr0\\"']/ contained
# `\u{…}`: 16 進 1〜6 桁で、サロゲートでなく 10FFFF 以下
syntax match onsaEscape /\\u{\%(\x\{1,6}}\)\@=\%(0*[dD][89a-fA-F]\x\x}\)\@!0*\%(\x\{1,5}\|10\x\{4}\)}/ contained
syntax match onsaEscape /{{\|}}/ contained
# 補間: `{` + 名前か self・Self + （`.` + 名前か 10 進の数字）の繰り返し + `}`
syntax match onsaInterpolation /{\h\w*\%(\.\%(\h\w*\|\d\+\)\)*}/ contained

syntax region onsaString start=/"/ skip=/\\./ end=/"/ end=/$/
      \ contains=onsaEscape,onsaEscapeError,onsaInterpolation,@Spell

syntax match onsaCharacter /'\%([^\\']\|\\\%(u{[^}']*}\|.\)\)'/ contains=onsaEscape,onsaEscapeError

# ---------------------------------------------------------------------------
# コメント（§6.3）。`///` ちょうど 3 つと `//!` は doc、`/` が 4 つ以上は普通の
# コメント。ブロックコメントは書けないので Error にする。

syntax keyword onsaTodo TODO FIXME XXX NOTE contained
syntax match onsaComment +//.*$+ contains=onsaTodo,@Spell
syntax match onsaDocComment +////\@!.*$+ contains=onsaTodo,@Spell
syntax match onsaDocComment +//!.*$+ contains=onsaTodo,@Spell
syntax region onsaBlockCommentError start=+/\*+ end=+\*/+

# ---------------------------------------------------------------------------
# 折り畳み（§6.4）

if fold
  syntax region onsaFoldBraces start=/{/ end=/}/ transparent fold contains=TOP
endif

syntax sync ccomment onsaBlockCommentError minlines=50

# ---------------------------------------------------------------------------
# 既定の強調（§6.2）

highlight default link onsaComment Comment
highlight default link onsaDocComment SpecialComment
highlight default link onsaTodo Todo
highlight default link onsaBlockCommentError Error
highlight default link onsaKeyword Keyword
highlight default link onsaConditional Conditional
highlight default link onsaRepeat Repeat
highlight default link onsaStatement Statement
highlight default link onsaStorageClass StorageClass
highlight default link onsaEffectKeyword Keyword
highlight default link onsaSelf Constant
highlight default link onsaBoolean Boolean
highlight default link onsaReserved Error
highlight default link onsaFlowModifier Special
highlight default link onsaClock Special
highlight default link onsaBuiltinType Type
highlight default link onsaType Type
highlight default link onsaEffectName PreProc
highlight default link onsaVariant Constant
highlight default link onsaConstant Constant
highlight default link onsaNumber Number
highlight default link onsaFloat Float
highlight default link onsaString String
highlight default link onsaEscape SpecialChar
highlight default link onsaEscapeError Error
highlight default link onsaInterpolation Special
highlight default link onsaCharacter Character
highlight default link onsaAttribute PreProc
highlight default link onsaFuncName Function
highlight default link onsaTilde Special
highlight default link onsaFlowCall Function
highlight default link onsaBuiltinFlow Function
highlight default link onsaMutMark Special
highlight default link onsaFeedback Special
highlight default link onsaUnderscore Special
highlight default link onsaOperator Operator

b:current_syntax = 'onsa'
