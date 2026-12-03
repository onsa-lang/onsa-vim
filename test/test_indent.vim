vim9script
# 字下げとバッファローカルの設定のテスト（SPEC.md §5.2、§5.3、§11.3）。
#
# 正しく字下げされた見本（どれも onsa fmt の正規形。`onsa fmt --check` で確かめた）の
# 字下げを全部 0 にしてから gg=G し、元に戻ることを確かめる。

def Load(lines: list<string>)
  enew!
  setline(1, lines)
  setfiletype onsa
enddef

# lines の字下げを 0 にしてから gg=G して、lines に戻ることを確かめる。
# 字下げの済んだものに gg=G しても変わらないことも確かめる。
def Reindent(lines: list<string>, name: string)
  Load(lines)
  normal! gg=G
  CompareLines(lines, name .. '（そのまま）')
  :%s/^\s\+//e
  normal! gg=G
  CompareLines(lines, name)
enddef

def CompareLines(want: list<string>, name: string)
  const got = getline(1, '$')
  assert_equal(len(want), len(got), name .. ': 行の数')
  for i in range(min([len(want), len(got)]))
    if got[i] !=# want[i]
      assert_report(printf('%s %d 行: 期待 [%s]、結果 [%s]', name, i + 1, want[i], got[i]))
    endif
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

# ---------------------------------------------------------------------------
# バッファローカルの設定（§5.2）

def g:Test_ftplugin_settings()
  Load(['fn f() {}'])
  assert_equal('// %s', &l:commentstring)
  assert_equal(':///,://!,://', &l:comments)
  for flag in ['c', 'r', 'o', 'q', 'l']
    assert_match(flag, &l:formatoptions)
  endfor
  assert_true(&l:expandtab)
  assert_equal(2, &l:shiftwidth)
  assert_equal(2, &l:softtabstop)
  assert_equal('.onsa', &l:suffixesadd)
  assert_equal('onsa#util#IncludeExpr()', &l:includeexpr)
  assert_equal('GetOnsaIndent()', &l:indentexpr)

  execute b:undo_ftplugin
  assert_equal(&g:commentstring, &l:commentstring)
  assert_equal(&g:comments, &l:comments)
  assert_equal(&g:shiftwidth, &l:shiftwidth)
  assert_equal(&g:suffixesadd, &l:suffixesadd)
  assert_equal(&g:includeexpr, &l:includeexpr)
  execute b:undo_indent
  assert_equal('', &l:indentexpr)
enddef

# ---------------------------------------------------------------------------
# 字下げ（§5.3）

# ブロック、継続した行（二項演算子・`=`・`.` の連鎖・`uses`・複数行の条件）、
# 継続を重ねないこと、括弧の中の継続
def g:Test_blocks_and_continuation()
  var lines =<< trim END
    struct Point {
      x: F32,
    }

    impl Point {
      pub fn new(x: F32) -> Point {
        Point { x: x }
      }

      pub fn scale(self, k: F32) -> Point {
        Point {
          x: self.x * k,
        }
      }
    }

    pub fn chain(
      a: F32,
      b: F32,
      c: Bool,
    ) -> F32
      uses {Alloc} {
      let s = 2.0 * a -
        b +
        1.0
      let t =
        a * b
      let p = Point.new(a)
        .scale(b)
        .scale(2.0)
      let u = two(a +
        b, 1.0)
      let v = two(a,
                  b) +
        1.0
      let x = s +
        Point {
          x: 1.0,
        }.x
      if c &&
        a > b {
        s + t + p.x + u + v + x
      } else if a < b {
        s
      } else {
        t
      }
    }

    fn two(a: F32, b: F32) -> F32 {
      a + b
    }
  END
  Reindent(lines, 'ブロックと継続')
enddef

# 括弧の中の並び: ブロック形、継続形（最初の要素の桁にそろえる）、入れ子、
# 引数の中の無名関数の本体と `})`、`use` と struct の並び
def g:Test_lists()
  var lines =<< trim END
    use std.array
    use std.math.{
      cos,
      sin,
    }

    pub struct Ring[T, const N: U32] {
      data: [T; N],
      priv head: U32,
    }

    fn two(a: F32, b: F32) -> F32 {
      a + b
    }

    pub fn lists(k: F32) -> F32 {
      let w: [F32; 4] = array.from_fn(fn(i: U32) -> F32 {
        k * F32.round_from(i)
      })
      let a = two(cos(k),
                  sin(k))
      let b = two(
        a,
        two(
          k,
          1.0,
        ),
      )
      let c = [
        1.0, 2.0,
        3.0,
      ]
      var r = Ring::[F32, 2] { data: [0.0; 2],
                               head: 0 }
      let q = Ring::[F32, 2] {
        data: [k; 2],
        head: 1,
      }
      w[0] + a + b + c[2] + r.data[0] + q.data[1]
    }
  END
  Reindent(lines, '並び')
enddef

# match の腕: 選択の `|` の継続、腕のブロック、値の match、継続の行の match
def g:Test_match_arms()
  var lines =<< trim END
    enum Mode {
      Off,
      Gain(F32),
    }

    fn pick(m: Mode, k: I32) -> F32 {
      var r: F32 = 0.0
      match k {
        0 |
          1 => { r = 1.0 },
        n if n > 10 => {
          r = 2.0
        },
        _ => {},
      }
      let g = match m {
        Mode.Off => 0.0,
        Mode.Gain(g) => g,
      }
      let h =
        match m {
          Mode.Off => 1.0,
          Mode.Gain(g) => g * 2.0,
        }
      r + g + h
    }
  END
  Reindent(lines, 'match の腕')
enddef

# 属性だけの行の次の行は段を足さない
def g:Test_attributes()
  var lines =<< trim END
    //! module doc

    /// 素朴なのこぎり波
    @export
    pub flow saw(
      @param(min: 20.0, max: 2000.0, default: 110.0, unit: "Hz")
      f0: F32 at block,
      // コメント
      @param(min: 0.0, max: 1.0, default: 0.5)
      gain: F32 at block,
    ) -> F32 at sample {
      let phase = prev~(^phase) + f0 / sample_rate()
      @mem(bulk) let line = delay~(phase, 64)
      gain * line
    }

    @fp(relaxed)
    pub rt fn mix(a: F32, b: F32) -> F32 {
      a + b
    }
  END
  Reindent(lines, '属性')
enddef

# コメントと文字列・文字の中の括弧は数えない。コメントだけの行は次の行にそろえる
def g:Test_comments_and_strings()
  var lines =<< trim END
    // ( [ { in a comment
    fn f(x: I32) -> I32 {
      let s = "([ in a string {{"
      let c = '{'
      let t = "{x} and }} and {{"
      let y = x *
        // 継続の途中のコメント
        2
      let z = two(x, // ( 行末のコメント
                  y)
      let w = z
        // 連鎖の前のコメント
        .abs()
      // 閉じ括弧の前のコメント
      w
    }

    fn two(a: I32, b: I32) -> I32 {
      a + b
    }
  END
  Reindent(lines, 'コメントと文字列')
enddef

# 要約版の全ての onsa のコードブロック（onsa fmt --check を通る）
def g:Test_primer_blocks()
  const blocks = OnsaBlocks(g:onsa_test_repo .. '/primer/onsa-primer.md')
  assert_true(len(blocks) >= 10, '要約版のコードブロックが少なすぎる')
  var i = 0
  for block in blocks
    i += 1
    Reindent(block, printf('要約版の %d 番目のブロック', i))
    bwipeout!
  endfor
enddef

# 長いファイル（約 1,000 行）でも正しく、遅くない（探索を打ち切る経路の確かめ）
def g:Test_long_file()
  var lines: list<string> = []
  for _ in range(4)
    for block in OnsaBlocks(g:onsa_test_repo .. '/primer/onsa-primer.md')
      lines += block + ['']
    endfor
  endfor
  assert_true(len(lines) >= 900)
  Load(lines)
  :%s/^\s\+//e
  const start = reltime()
  normal! gg=G
  const elapsed = reltimefloat(reltime(start))
  CompareLines(lines, '長いファイル')
  assert_true(elapsed < 10.0, printf('gg=G に %.2f 秒かかった', elapsed))
enddef

# 入力しながらの字下げ（'indentkeys'）
def g:Test_typing()
  Load(['fn f(x: I32) -> I32 {', '  let y = x +'])
  # 二項演算子で終わる行の次は 1 段深い
  normal! Go2
  assert_equal('    2', getline(3))
  # 継続の後の文は元の段に戻る
  normal! oy
  assert_equal('  y', getline(4))
  # 閉じ括弧を打つと開き括弧の行にそろう
  normal! o}
  assert_equal('}', getline(5))

  Load(['fn g(x: I32) -> I32 {', '  let y = x'])
  # `.` で始まる行は前の行に継続する
  normal! Go.abs()
  assert_equal('    .abs()', getline(3))
  normal! oy
  assert_equal('  y', getline(4))

  # struct リテラルの残りの `...` は継続でない
  Load(['fn k() -> P {', '  P {', '    x: 1.0,'])
  normal! Go...
  assert_equal('    ...', getline(4))

  # `uses` で始まる行は前の行に継続する
  Load(['fn u() -> I32'])
  normal! Gouses {Alloc} {
  assert_equal('  uses {Alloc} {', getline(2))
  normal! o1
  assert_equal('  1', getline(3))
  normal! o}
  assert_equal('}', getline(4))

  Load(['fn h(', '  x: I32,'])
  normal! Go) -> I32 {
  assert_equal(') -> I32 {', getline(3))
  normal! ox
  assert_equal('  x', getline(4))
enddef
