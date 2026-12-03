vim9script
# 位置の変換と編集の適用（SPEC.md §4.3.5、§7.2.4、§7.2.5）

def Span(l1: number, c1: number, l2: number, c2: number): dict<any>
  return {file: 'a.onsa', line: l1, col: c1, end_line: l2, end_col: c2}
enddef

def Edit(l1: number, c1: number, l2: number, c2: number, text: string): dict<any>
  return {span: Span(l1, c1, l2, c2), replace: text}
enddef

def g:Test_char_to_byte_col_ascii_and_multibyte()
  assert_equal(1, onsa#diag#CharToByteCol('abc', 1))
  assert_equal(3, onsa#diag#CharToByteCol('abc', 3))
  assert_equal(4, onsa#diag#CharToByteCol('abc', 4))   # 行末
  assert_equal(4, onsa#diag#CharToByteCol('abc', 9))   # 行末より先
  # 「あ」は 3 バイト: 「あい」の 2 文字目は 4 バイト目
  assert_equal(4, onsa#diag#CharToByteCol('あい', 2))
  assert_equal(7, onsa#diag#CharToByteCol('あい', 3))
enddef

def g:Test_char_to_byte_col_counts_combining_chars_separately()
  # e + U+0301（結合文字）+ x: スカラー値で 3 文字。x は 3 文字目で、e(1) + U+0301(2) の後の 4 バイト目
  const s = "éx"
  assert_equal(4, onsa#diag#CharToByteCol(s, 3))
enddef

def g:Test_byte_span_past_last_line()
  const pos = onsa#diag#ByteSpan(['ab', 'cd'], Span(3, 1, 3, 1))
  assert_equal({lnum: 2, col: 3, end_lnum: 2, end_col: 3}, pos)
enddef

def g:Test_apply_replace_in_one_line()
  const out = onsa#edit#ApplyToLines(['fn f(a: i32) {', '}'], [Edit(1, 9, 1, 12, 'I32')])
  assert_equal(['fn f(a: I32) {', '}'], out)
enddef

def g:Test_apply_insert_and_delete()
  assert_equal(['abXc'], onsa#edit#ApplyToLines(['abc'], [Edit(1, 3, 1, 3, 'X')]))
  assert_equal(['ac'], onsa#edit#ApplyToLines(['abc'], [Edit(1, 2, 1, 3, '')]))
enddef

def g:Test_apply_multiline_replace_and_newline_insert()
  # 2 行にまたがる範囲を 1 行に
  assert_equal(['a/*x*/b'], onsa#edit#ApplyToLines(['a/*x', '*/b'], [Edit(1, 2, 2, 3, '/*x*/')]))
  # 改行を含む挿入で行が増える
  assert_equal(['use a.b', 'fn f() {}'], onsa#edit#ApplyToLines(['fn f() {}'], [Edit(1, 1, 1, 1, "use a.b\n")]))
enddef

def g:Test_apply_several_edits_in_any_order()
  # <T> を [T] にする候補は < と > を置き換える二つの編集（§18.1）
  const edits = [Edit(1, 4, 1, 5, '['), Edit(1, 6, 1, 7, ']')]
  assert_equal(['f::[T]()'], onsa#edit#ApplyToLines(['f::<T>()'], edits))
  assert_equal(['f::[T]()'], onsa#edit#ApplyToLines(['f::<T>()'], reverse(copy(edits))))
enddef

def g:Test_apply_with_multibyte_before_the_span()
  # 全角の後ろの i32
  const out = onsa#edit#ApplyToLines(['// 値 i32'], [Edit(1, 6, 1, 9, 'I32')])
  assert_equal(['// 値 I32'], out)
enddef

def g:Test_apply_at_end_of_file_after_final_newline()
  # 'b' の最後の改行の後ろ（3 行目の 1 列目）への挿入
  const out = onsa#edit#ApplyToLines(['a', 'b', ''], [Edit(3, 1, 3, 1, "c\n")])
  assert_equal(['a', 'b', 'c', ''], out)
enddef

def g:Test_apply_fix_to_buffer_and_disk_and_undo()
  const dir = tempname()
  mkdir(dir, 'p')
  writefile(['fn f(a: i32) {', '}'], dir .. '/a.onsa')
  writefile(['fn g(b: i32) {', '}'], dir .. '/b.onsa')
  # a.onsa は読み込み、b.onsa は読み込まない
  execute 'edit ' .. fnameescape(dir .. '/a.onsa')
  const fix = {title: 't', edits: [
    {span: {file: 'a.onsa', line: 1, col: 9, end_line: 1, end_col: 12}, replace: 'I32'},
    {span: {file: 'b.onsa', line: 1, col: 9, end_line: 1, end_col: 12}, replace: 'I32'},
  ]}
  const snap = onsa#edit#ApplyFix(dir, fix)
  assert_equal(['fn f(a: I32) {', '}'], getline(1, '$'))
  assert_false(&modified)
  assert_equal(['fn f(a: I32) {', '}'], readfile(dir .. '/a.onsa'))
  assert_equal(['fn g(b: I32) {', '}'], readfile(dir .. '/b.onsa'))
  # バッファの変更は undo でも戻せる
  silent undo
  assert_equal(['fn f(a: i32) {', '}'], getline(1, '$'))
  silent redo
  # 控えで取り消す
  onsa#edit#Undo(snap)
  assert_equal(['fn f(a: i32) {', '}'], getline(1, '$'))
  assert_equal(['fn f(a: i32) {', '}'], readfile(dir .. '/a.onsa'))
  assert_equal(['fn g(b: i32) {', '}'], readfile(dir .. '/b.onsa'))
  delete(dir, 'rf')
enddef

def g:Test_undo_refuses_when_changed_after_apply()
  const dir = tempname()
  mkdir(dir, 'p')
  writefile(['let a = i32'], dir .. '/a.onsa')
  const snap = onsa#edit#ApplyFix(dir, {title: 't', edits: [
    {span: {file: 'a.onsa', line: 1, col: 9, end_line: 1, end_col: 12}, replace: 'I32'}]})
  writefile(['something else'], dir .. '/a.onsa')
  var failed = ''
  try
    onsa#edit#Undo(snap)
  catch
    failed = v:exception
  endtry
  assert_match('^onsa:', failed)
  assert_equal(['something else'], readfile(dir .. '/a.onsa'))
  delete(dir, 'rf')
enddef

def g:Test_replace_buffer_lines_keeps_unchanged_lines()
  new
  setline(1, ['a', 'b', 'c', 'd'])
  onsa#edit#ReplaceBufferLines(bufnr(), ['a', 'B', 'B2', 'd'])
  assert_equal(['a', 'B', 'B2', 'd'], getline(1, '$'))
  onsa#edit#ReplaceBufferLines(bufnr(), ['a', 'd'])
  assert_equal(['a', 'd'], getline(1, '$'))
  onsa#edit#ReplaceBufferLines(bufnr(), ['x', 'a', 'd', 'y'])
  assert_equal(['x', 'a', 'd', 'y'], getline(1, '$'))
  bwipeout!
enddef

def g:Test_span_text_and_edit_description()
  assert_equal('i32', onsa#diag#SpanText(['fn f(a: i32)'], Span(1, 9, 1, 12)))
  assert_equal("x\ny", onsa#diag#SpanText(['ax', 'yb'], Span(1, 2, 2, 2)))
  const dir = tempname()
  mkdir(dir, 'p')
  writefile(['fn f(a: i32)'], dir .. '/a.onsa')
  assert_equal('a.onsa:1:9  `i32` を `I32` に置き換え', onsa#diag#EditDesc(dir, Edit(1, 9, 1, 12, 'I32')))
  assert_equal('a.onsa:1:1  `use x␊` を挿入', onsa#diag#EditDesc(dir, Edit(1, 1, 1, 1, "use x\n")))
  assert_equal('a.onsa:1:9  `i32` を削除', onsa#diag#EditDesc(dir, Edit(1, 9, 1, 12, '')))
  delete(dir, 'rf')
enddef

def g:Test_parse_text_diagnostics()
  const text = "dsp/bad.onsa:3:1: error[E0002]: expected an expression, found `}`\n  }\n  ^\n/abs/x.onsa:2:5: error[E0200]: nope"
  const ds = onsa#diag#ParseText(text, '/root')
  assert_equal(2, len(ds))
  assert_equal('/root/dsp/bad.onsa', ds[0].span.file)
  assert_equal([3, 1, 'E0002'], [ds[0].span.line, ds[0].span.col, ds[0].code])
  assert_equal('/abs/x.onsa', ds[1].span.file)
enddef
