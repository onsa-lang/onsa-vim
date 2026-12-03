vim9script
# ファイルタイプの判定とシンタックスハイライトのテスト（SPEC.md §5.1、§6、§11.3）。
#
# 見本の行をバッファに置いて filetype を onsa にし、見本の語の全ての桁の強調グループ
# （synIDattr(synID(行, 桁, 1), 'name')）が §6.2 のグループになることを確かめる。
# グループが '' のものは強調しない（`.` の直後の名前など）。

def Load(lines: list<string>)
  enew!
  setline(1, lines)
  setfiletype onsa
enddef

# lnum 行の nth 番目の needle の全ての桁が group であることを確かめる
def Check(lnum: number, needle: string, group: string, nth: number = 1)
  const line = getline(lnum)
  var idx = -1
  for _ in range(nth)
    idx = stridx(line, needle, idx + 1)
    if idx < 0
      assert_report(printf('%d 行に %s（%d 番目）がありません: %s', lnum, needle, nth, line))
      return
    endif
  endfor
  for i in range(len(needle))
    const got = synIDattr(synID(lnum, idx + 1 + i, 1), 'name')
    if got !=# group
      assert_report(printf('%d 行 %s（%d 番目）の %d 字目: 期待 %s、結果 %s: %s',
        lnum, needle, nth, i + 1, string(group), string(got), line))
      return
    endif
  endfor
enddef

# lnum 行の最初の context の中の sub の全ての桁が group であることを確かめる
def CheckIn(lnum: number, context: string, sub: string, group: string)
  const line = getline(lnum)
  const at = stridx(line, context)
  if at < 0
    assert_report(printf('%d 行に %s がありません: %s', lnum, context, line))
    return
  endif
  const idx = at + stridx(context, sub)
  for i in range(len(sub))
    const got = synIDattr(synID(lnum, idx + 1 + i, 1), 'name')
    if got !=# group
      assert_report(printf('%d 行 %s の %s: 期待 %s、結果 %s: %s',
        lnum, context, sub, string(group), string(got), line))
      return
    endif
  endfor
enddef

# 空白で区切った語を一つずつ確かめる
def CheckWords(lnum: number, group: string)
  for w in split(getline(lnum))
    Check(lnum, w, group)
  endfor
enddef

# Markdown の ```onsa のコードブロックを取り出す
def OnsaBlocks(path: string): list<list<string>>
  var blocks: list<list<string>> = []
  var cur: list<string> = []
  var inside = false
  for line in readfile(path)
    if !inside && line =~ '^```onsa\s*$'
      inside = true
      cur = []
    elseif inside && line =~ '^```\s*$'
      inside = false
      blocks->add(cur)
    elseif inside
      cur->add(line)
    endif
  endfor
  return blocks
enddef

# バッファの全ての桁を調べ、Error につながるグループの位置を返す
def ErrorPositions(): list<string>
  var found: list<string> = []
  for lnum in range(1, line('$'))
    const line = getline(lnum)
    for col in range(1, len(line))
      const name = synIDattr(synID(lnum, col, 1), 'name')
      if name =~# '^onsa\%(BlockCommentError\|Reserved\|EscapeError\)$'
        found->add(printf('%d:%d %s: %s', lnum, col, name, line))
        break
      endif
    endfor
  endfor
  return found
enddef

# ---------------------------------------------------------------------------
# ファイルタイプ

def g:Test_ftdetect()
  const dir = tempname()
  mkdir(dir, 'p')
  execute 'edit ' .. fnameescape(dir .. '/main.onsa')
  assert_equal('onsa', &filetype)
  assert_equal('onsa', b:current_syntax)
  bwipeout!
  delete(dir, 'rf')
enddef

# 何にでも当てはまる判定（`* setfiletype txt`）が先にあっても onsa になる。
def g:Test_ftdetect_overrides_catch_all()
  augroup onsa_test_catch_all
    autocmd!
    autocmd BufNewFile,BufRead * setfiletype txt
  augroup END
  # 本物の利用者の設定と同じく、onsa の判定を catch-all の後に並べ直す。
  augroup filetypedetect
    autocmd! BufNewFile,BufRead *.onsa
  augroup END
  execute 'augroup filetypedetect | source ' .. fnameescape(g:onsa_test_repo .. '/ftdetect/onsa.vim') .. ' | augroup END'
  const dir = tempname()
  mkdir(dir, 'p')
  try
    execute 'edit ' .. fnameescape(dir .. '/main.onsa')
    assert_equal('onsa', &filetype)
    assert_equal('onsa', b:current_syntax)
    bwipeout!
  finally
    augroup onsa_test_catch_all
      autocmd!
    augroup END
    augroup! onsa_test_catch_all
    delete(dir, 'rf')
  endtry
enddef

# ---------------------------------------------------------------------------
# コメント

def g:Test_comments()
  var lines =<< trim END
    // comment TODO FIXME XXX NOTE here
    /// doc comment
    //! module doc
    ////////////
    //// four slashes
    let a = 1 /* block */ + 2
    let p = "a // b"
    let q = 1 // trailing
    /* start
    still */ let r = 1
    /// doc TODO
  END
  Load(lines)
  Check(1, '// comment ', 'onsaComment')
  Check(1, 'TODO', 'onsaTodo')
  Check(1, 'FIXME', 'onsaTodo')
  Check(1, 'XXX', 'onsaTodo')
  Check(1, 'NOTE', 'onsaTodo')
  Check(1, ' here', 'onsaComment')
  Check(2, '/// doc comment', 'onsaDocComment')
  Check(3, '//! module doc', 'onsaDocComment')
  Check(4, '////////////', 'onsaComment')
  Check(5, '//// four slashes', 'onsaComment')
  Check(6, '/* block */', 'onsaBlockCommentError')
  Check(6, '+', 'onsaOperator')
  Check(6, '2', 'onsaNumber')
  Check(7, '"a // b"', 'onsaString')
  Check(8, '// trailing', 'onsaComment')
  Check(9, '/* start', 'onsaBlockCommentError')
  Check(10, 'still */', 'onsaBlockCommentError')
  Check(10, 'let', 'onsaKeyword')
  Check(11, 'TODO', 'onsaTodo')
  Check(11, '/// doc', 'onsaDocComment')
enddef

# ---------------------------------------------------------------------------
# キーワード

def g:Test_keywords()
  var lines =<< trim END
    struct enum trait impl effect handler extern target test type const let var use as par assert
    if else match
    for in while
    break continue return
    pub priv rt inout move unsafe blocking
    uses with handle
    self Self
    true false
    clock ser static
    extern "C" lib "m" {
    let lib = 1
    fn
    flow
    at
  END
  Load(lines)
  CheckWords(1, 'onsaKeyword')
  CheckWords(2, 'onsaConditional')
  CheckWords(3, 'onsaRepeat')
  CheckWords(4, 'onsaStatement')
  CheckWords(5, 'onsaStorageClass')
  CheckWords(6, 'onsaEffectKeyword')
  CheckWords(7, 'onsaSelf')
  CheckWords(8, 'onsaBoolean')
  CheckWords(9, 'onsaReserved')
  Check(10, 'extern', 'onsaKeyword')
  Check(10, '"C"', 'onsaString')
  Check(10, 'lib', 'onsaKeyword')
  Check(10, '"m"', 'onsaString')
  # extern の見出しの外の lib は普通の名前
  Check(11, 'lib', '')
  Check(12, 'fn', 'onsaKeyword')
  Check(13, 'flow', 'onsaKeyword')
  Check(14, 'at', 'onsaKeyword')
enddef

# `.` の直後のキーワードと数は名前として読む（§6.3）
def g:Test_member_names()
  var lines =<< trim END
    let a = s.clock + d.delay + t.0.1 + x.match + y.static + z.test.at
    use std.dsp.test.{impulse}
    let n = 1.abs() + p.x
  END
  Load(lines)
  Check(1, 'clock', '')
  Check(1, 'delay', '')
  Check(1, '.0.1', '')
  Check(1, 'match', '')
  Check(1, 'static', '')
  Check(1, 'test.at', '')
  Check(2, 'use', 'onsaKeyword')
  Check(2, 'test', '')
  Check(3, '1', 'onsaNumber')
  Check(3, '.abs', '')
enddef

# ---------------------------------------------------------------------------
# 名前と型

def g:Test_types_and_constants()
  var lines =<< trim END
    I8 I16 I32 I64 U8 U16 U32 U64 F32 F64 Bool Char Str Bytes
    Array Map Set Buf Span Ptr FixedStr Option Result
    Fs Stdout Stdin Clock Random Log Alloc Block
    Some None Ok Err
    const MAX_VOICES: U32 = 16
    let v: Voice = Voice.new(T.ZERO, N, LIMIT, Ord)
    let k = F32.PI + I32.MAX + Shape.Circle + lp.Params + Mode.Off
    fn render(n: U32) -> Buf[F32] uses {Alloc} {
    use std.io.{Stdin, Stdout}
  END
  Load(lines)
  CheckWords(1, 'onsaBuiltinType')
  CheckWords(2, 'onsaBuiltinType')
  CheckWords(3, 'onsaEffectName')
  CheckWords(4, 'onsaVariant')
  Check(5, 'MAX_VOICES', 'onsaConstant')
  Check(5, 'U32', 'onsaBuiltinType')
  Check(6, 'Voice', 'onsaType')
  Check(6, 'Voice', 'onsaType', 2)
  Check(6, '.new', '')
  Check(6, 'T', 'onsaType')
  Check(6, 'ZERO', 'onsaConstant')
  # 1 字の名前は型として扱う
  Check(6, 'N', 'onsaType')
  Check(6, 'LIMIT', 'onsaConstant')
  Check(6, 'Ord', 'onsaType')
  Check(7, 'F32', 'onsaBuiltinType')
  Check(7, 'PI', 'onsaConstant')
  Check(7, 'I32', 'onsaBuiltinType')
  Check(7, 'MAX', 'onsaConstant')
  Check(7, 'Shape', 'onsaType')
  Check(7, 'Circle', 'onsaType')
  Check(7, 'lp', '')
  Check(7, 'Params', 'onsaType')
  Check(7, 'Off', 'onsaType')
  Check(8, 'render', 'onsaFuncName')
  Check(8, 'uses', 'onsaEffectKeyword')
  Check(8, 'Alloc', 'onsaEffectName')
  Check(9, 'Stdin', 'onsaEffectName')
  Check(9, 'Stdout', 'onsaEffectName')
enddef

def g:Test_function_names()
  var lines =<< trim END
    pub fn wrap01(x: F32) -> F32 {
    pub flow voice(f0: F32 at block) -> F32 at sample {
    pub target rt fn exp[T: Float](x: T) -> T
    let w = array.from_fn(fn(i: U32) -> F32 { 1.0 })
  END
  Load(lines)
  Check(1, 'wrap01', 'onsaFuncName')
  Check(1, 'fn', 'onsaKeyword')
  Check(2, 'flow', 'onsaKeyword')
  Check(2, 'voice', 'onsaFuncName')
  Check(3, 'exp', 'onsaFuncName')
  Check(4, 'fn', 'onsaKeyword', 2)
  Check(4, '(i', '')
  Check(4, 'from_fn', '')
enddef

def g:Test_attributes()
  var lines =<< trim END
    @export
    @param(min: 20.0, max: 2000.0, default: 110.0, unit: "Hz")
    @fp(relaxed) @mem(bulk) let line = delay~(x, 4)
    k @ LIMIT => 1,
  END
  Load(lines)
  Check(1, '@export', 'onsaAttribute')
  Check(2, '@param', 'onsaAttribute')
  Check(2, '20.0', 'onsaFloat')
  Check(2, '"Hz"', 'onsaString')
  Check(3, '@fp', 'onsaAttribute')
  Check(3, 'relaxed', '')
  Check(3, '@mem', 'onsaAttribute')
  # `@` の後に空白のあるパターンの `@` は属性にしない
  Check(4, '@', '')
  Check(4, 'LIMIT', 'onsaConstant')
enddef

def g:Test_underscore()
  Load(['let _ = f(x_)', 'Some(_) => 1,', 'for _ in 0 ..< n {'])
  Check(1, '_', 'onsaUnderscore')
  Check(1, 'x_', '')
  Check(2, '_', 'onsaUnderscore')
  Check(3, '_', 'onsaUnderscore')
enddef

# ---------------------------------------------------------------------------
# リテラル

def g:Test_numbers()
  var lines =<< trim END
    let n = 42 + 0xFF + 0b1010 + 1_000_000 + 1.0 + 1.5 + 2.5e-3 + 48e3 + 1.0e-9 + 0x1F_FF
    let t = p.0 + q.0.1 + 017 + 1u8 + 0XAB + 0B11 + 1E3 + 1_0.5_0
  END
  Load(lines)
  Check(1, '42', 'onsaNumber')
  Check(1, '0xFF', 'onsaNumber')
  Check(1, '0b1010', 'onsaNumber')
  Check(1, '1_000_000', 'onsaNumber')
  Check(1, '1.0', 'onsaFloat')
  Check(1, '1.5', 'onsaFloat')
  Check(1, '2.5e-3', 'onsaFloat')
  Check(1, '48e3', 'onsaFloat')
  Check(1, '1.0e-9', 'onsaFloat')
  Check(1, '0x1F_FF', 'onsaNumber')
  # タプルの添字は数にしない
  Check(2, '.0 ', '')
  Check(2, '.0.1', '')
  # 誤りの形も普通に強調し、判定はコンパイラに任せる
  Check(2, '017', 'onsaNumber')
  Check(2, '1u8', 'onsaNumber')
  Check(2, '0XAB', 'onsaNumber')
  Check(2, '0B11', 'onsaNumber')
  Check(2, '1E3', 'onsaFloat')
  Check(2, '1_0.5_0', 'onsaFloat')
enddef

def g:Test_strings()
  var lines =<< trim END
    let s = "plain \n \t \r \0 \\ \" \' \u{1F600} \u{41} \u{10FFFF} end"
    let e = "\x41 \b \a A \u{D800} \u{110000} \u{} \u{1234567} \q"
    let i = "{{x}} {n} {p.x} {self.gain} {Self.N} {t.0} {MAX_VOICES} {F32.PI} {f(x)} {x + 1} {xs[0]}"
    let u = "open {n}
    let v = 1
    let w = "$" + ""
  END
  Load(lines)
  Check(1, '"plain ', 'onsaString')
  Check(1, '\n', 'onsaEscape')
  Check(1, '\t', 'onsaEscape')
  Check(1, '\r', 'onsaEscape')
  Check(1, '\0', 'onsaEscape')
  Check(1, '\\', 'onsaEscape')
  Check(1, '\"', 'onsaEscape')
  Check(1, '\''', 'onsaEscape')
  Check(1, '\u{1F600}', 'onsaEscape')
  Check(1, '\u{41}', 'onsaEscape')
  Check(1, '\u{10FFFF}', 'onsaEscape')
  Check(1, ' end"', 'onsaString')
  Check(1, 'let', 'onsaKeyword')
  Check(2, '\x', 'onsaEscapeError')
  Check(2, '41', 'onsaString')
  Check(2, '\b', 'onsaEscapeError')
  Check(2, '\a', 'onsaEscapeError')
  Check(2, '\u', 'onsaEscapeError')
  Check(2, '\u{D800}', 'onsaEscapeError')
  Check(2, '\u{110000}', 'onsaEscapeError')
  Check(2, '\u{}', 'onsaEscapeError')
  Check(2, '\u{1234567}', 'onsaEscapeError')
  Check(2, '\q', 'onsaEscapeError')
  Check(3, '{{', 'onsaEscape')
  Check(3, 'x', 'onsaString')
  Check(3, '}}', 'onsaEscape')
  Check(3, '{n}', 'onsaInterpolation')
  Check(3, '{p.x}', 'onsaInterpolation')
  Check(3, '{self.gain}', 'onsaInterpolation')
  Check(3, '{Self.N}', 'onsaInterpolation')
  Check(3, '{t.0}', 'onsaInterpolation')
  Check(3, '{MAX_VOICES}', 'onsaInterpolation')
  Check(3, '{F32.PI}', 'onsaInterpolation')
  # 名前の経路でない穴は補間として強調しない
  Check(3, '{f(x)}', 'onsaString')
  Check(3, '{x + 1}', 'onsaString')
  Check(3, '{xs[0]}', 'onsaString')
  # 閉じない文字列は行末まで
  Check(4, '"open ', 'onsaString')
  Check(4, '{n}', 'onsaInterpolation')
  Check(5, 'let', 'onsaKeyword')
  Check(5, '1', 'onsaNumber')
  Check(6, '"$"', 'onsaString')
  Check(6, '""', 'onsaString')
enddef

def g:Test_characters()
  Load(['let c = ''a'' + ''\n'' + ''\'''' + ''\u{41}'' + ''{'' + ''\x'''])
  Check(1, '''a''', 'onsaCharacter')
  Check(1, '''', 'onsaCharacter', 3)
  Check(1, '\n', 'onsaEscape')
  Check(1, '\''', 'onsaEscape')
  Check(1, '\u{41}', 'onsaEscape')
  Check(1, '''{''', 'onsaCharacter')
  Check(1, '\x', 'onsaEscapeError')
  Check(1, '+', 'onsaOperator')
enddef

# ---------------------------------------------------------------------------
# flow の印

def g:Test_flow_marks()
  var lines =<< trim END
    let y = saw~(f0).when~(c).reset_if~(r) + filters.resonator~(x) + prev~(^y) + delay~(x, 4)
    let a = if~ on { x } else { y } + match~ w { _ => 1 } + par~ i in 0 ..< 4 { lp~(x, 0.1) }
    let d = lp~(x, 0.3).down~(2).up~(2) + vdelay~(x, sample_rate(), 96) + sample_tick()
    buf.push!(x)
    t.put_float::[F64]!(1.5, 2)
    let b = x.f!=y && !done
    let e = prev~(^env * 0.999, 1.0) + (a ^ b)
  END
  Load(lines)
  Check(1, 'saw', 'onsaFlowCall')
  Check(1, '~', 'onsaTilde', 1)
  Check(1, '.', '', 1)
  Check(1, 'when', 'onsaFlowModifier')
  Check(1, '~', 'onsaTilde', 2)
  Check(1, 'reset_if', 'onsaFlowModifier')
  Check(1, 'filters', '')
  Check(1, 'resonator', 'onsaFlowCall')
  Check(1, 'prev', 'onsaBuiltinFlow')
  Check(1, '^y', 'onsaFeedback')
  Check(1, 'delay', 'onsaBuiltinFlow')
  Check(2, 'if', 'onsaConditional')
  Check(2, '~', 'onsaTilde', 1)
  Check(2, 'match', 'onsaConditional')
  Check(2, '~', 'onsaTilde', 2)
  Check(2, 'par', 'onsaKeyword')
  Check(2, '~', 'onsaTilde', 3)
  Check(2, 'lp', 'onsaFlowCall')
  Check(3, 'down', 'onsaFlowModifier')
  Check(3, 'up', 'onsaFlowModifier')
  Check(3, 'vdelay', 'onsaBuiltinFlow')
  Check(3, 'sample_rate', 'onsaBuiltinFlow')
  Check(3, 'sample_tick', 'onsaBuiltinFlow')
  Check(4, 'push', '')
  Check(4, '!', 'onsaMutMark')
  Check(5, '!', 'onsaMutMark')
  # `!=` は演算子、前置の `!` も演算子
  Check(6, '!=', 'onsaOperator')
  Check(6, '!', 'onsaOperator', 2)
  Check(7, '^env', 'onsaFeedback')
  Check(7, '^', 'onsaOperator', 2)
enddef

def g:Test_clocks()
  var lines =<< trim END
    flow f(x: F32 at sample, k: F32 at block, c: F32 at init, m: U32 at event) -> F32 at sample {
    let d = x at (sample / 4)
    let s = sample + block
  END
  Load(lines)
  Check(1, 'at', 'onsaKeyword')
  Check(1, 'sample', 'onsaClock')
  Check(1, 'block', 'onsaClock')
  Check(1, 'init', 'onsaClock')
  Check(1, 'event', 'onsaClock')
  Check(1, 'sample', 'onsaClock', 2)
  Check(2, 'sample', 'onsaClock')
  # `at` の後ろでない語はクロックにしない
  Check(3, 'sample', '')
  Check(3, 'block', '')
enddef

# ---------------------------------------------------------------------------
# 演算子

def g:Test_operators()
  var lines =<< trim END
    a + b - c * d / e % f
    a +% b -% c *% d
    a +| b -| c *| d
    for i in 0 ..< n {
    for i in 0 ..= n {
    fn f() -> I32 {
    _ => 1,
    a == b != c < d <= e > f >= g
    a && b || !c
    a & b | c ^ d << e >> f
    let x = 1
  END
  Load(lines)
  for [lnum, ops] in [
      [1, ['+', '-', '*', '/', '%']],
      [2, ['+%', '-%', '*%']],
      [3, ['+|', '-|', '*|']],
      [4, ['..<']],
      [5, ['..=']],
      [6, ['->']],
      [7, ['=>']],
      [8, ['==', '!=', '<', '<=', '>', '>=']],
      [9, ['&&', '||', '!']],
      [10, ['&', '|', '^', '<<', '>>']],
      [11, ['=']],
      ]
    for op in ops
      CheckIn(lnum, op =~ '^!$' ? '!c' : ' ' .. op .. ' ', op, 'onsaOperator')
    endfor
  endfor
enddef

# ---------------------------------------------------------------------------
# 設定変数

def g:Test_types_by_case_off()
  g:onsa_highlight_types_by_case = 0
  try
    Load(['let v: Voice = Voice.new(MAX_VOICES, Shape.Circle, I32.MAX, Some(T))'])
    Check(1, 'Voice', '')
    Check(1, 'MAX_VOICES', '')
    Check(1, 'Shape', '')
    Check(1, 'Circle', '')
    Check(1, 'MAX', '', 2)
    Check(1, 'T', '')
    # キーワードの型と列挙子は残る
    Check(1, 'I32', 'onsaBuiltinType')
    Check(1, 'Some', 'onsaVariant')
  finally
    unlet g:onsa_highlight_types_by_case
  endtry
enddef

def g:Test_operators_off()
  g:onsa_highlight_operators = 0
  try
    Load(['let y = a + b -> c => d ..< e'])
    Check(1, '=', '')
    Check(1, '+', '')
    Check(1, '->', '')
    Check(1, '..<', '')
  finally
    unlet g:onsa_highlight_operators
  endtry
enddef

def g:Test_fold()
  g:onsa_fold = 1
  try
    var lines =<< trim END
      fn f() -> I32 {
        let s = "{"
        if true {
          1
        } else {
          2
        }
      }
      const A: I32 = 1
    END
    Load(lines)
    assert_equal('syntax', &l:foldmethod)
    assert_equal(1, foldlevel(2))
    assert_equal(2, foldlevel(4))
    assert_equal(2, foldlevel(6))
    assert_equal(0, foldlevel(9))
    # 折り畳みの範囲の中でも強調は変わらない
    Check(2, 'let', 'onsaKeyword')
    Check(2, '"{"', 'onsaString')
    execute b:undo_ftplugin
    assert_notequal('syntax', &l:foldmethod)
  finally
    unlet g:onsa_fold
    setlocal foldmethod&
  endtry
enddef

# ---------------------------------------------------------------------------
# 正しいコードを誤って Error にしない

def g:Test_primer_has_no_error_groups()
  const blocks = OnsaBlocks(g:onsa_test_repo .. '/primer/onsa-primer.md')
  assert_true(len(blocks) >= 10, '要約版のコードブロックが少なすぎる')
  var i = 0
  for block in blocks
    i += 1
    Load(block)
    for e in ErrorPositions()
      assert_report(printf('要約版の %d 番目の onsa ブロック %s', i, e))
    endfor
    bwipeout!
  endfor
enddef

# 仕様の例（onsalang の spec/17-examples.md §17.3〜§17.4）の抜粋
def g:Test_spec_example()
  var lines =<< trim END
    use std.math.{exp, cos}

    /// 二極レゾネータ。極は r·e^{±jw} にあり、bw > 0 なら |r| < 1 で安定。
    pub flow resonator(x: F32 at sample, fc: F32 at block, bw: F32 at block) -> F32 at sample {
      let r = exp(-(F32.PI * bw) / sample_rate()) // block
      let y1 = prev~(^y)                          // sample: ^y は下で定義される y（帰還）
      let y = (1.0 - r) * x + b1 * y1 - b2 * y2   // sample: y[n] = g·x + b1·y[n-1] − r²·y[n-2]
      y
    }

    @export
    pub flow voice(
      @param(min: 20.0, max: 2000.0, default: 110.0, unit: "Hz", scale: "log")
      f0: F32 at block,
    ) -> F32 at sample {
      let src = saw~(f0)
      let f1 = resonator~(src, 700.0, 80.0) // 80.0: 定数から block へ昇格
      f1 * smooth~(gain, 0.01)
    }

    test "resonator decays" {
      let o = resonator.render(resonator.Params { fc: 500.0, bw: 100.0 },
                               impulse(48000), 48000.0)
      assert energy(o.out, 47000, 48000) < 1.0e-12
    }
  END
  Load(lines)
  assert_equal([], ErrorPositions())
  Check(3, '/// 二極', 'onsaDocComment')
  Check(4, 'resonator', 'onsaFuncName')
  Check(5, 'PI', 'onsaConstant')
  Check(5, '// block', 'onsaComment')
  Check(6, '^y', 'onsaFeedback')
  Check(11, '@export', 'onsaAttribute')
  Check(12, 'voice', 'onsaFuncName')
  Check(16, 'saw', 'onsaFlowCall')
  Check(17, 'resonator', 'onsaFlowCall')
  Check(18, 'smooth', 'onsaFlowCall')
  Check(21, 'test', 'onsaKeyword')
  Check(21, '"resonator decays"', 'onsaString')
  Check(22, 'render', '')
  Check(22, 'Params', 'onsaType')
  Check(24, 'assert', 'onsaKeyword')
  Check(24, '1.0e-12', 'onsaFloat')
enddef
