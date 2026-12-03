vim9script
# 診断（SPEC.md §2.2、§4.3.4〜§4.3.6）: onsa の出力の解析、位置の変換、quickfix、サイン、
# 文字の表示。

import autoload 'onsa/util.vim'

# ---------------------------------------------------------------------------
# 出力の解析（§4.3.4 の終了コードの表）

# --json の出力を解析して文書（dict）を返す。結果として扱えない出力は 'onsa:' の例外にする。
export def ParseJson(res: dict<any>, what: string): dict<any>
  const status: number = res.status
  if status == 101
    util.ShowOutput('onsa://output', ['onsa の内部エラー（コンパイラの不具合）', ''] + split(res.err, "\n"))
    throw $'onsa: {what}: onsa の内部エラーです（コンパイラの不具合）。onsa://output を見てください'
  endif
  const looks_json = res.out =~ '^\_s*{'
  if status == 0 || status == 1 || (status == 2 && looks_json)
    var doc: any
    try
      doc = json_decode(res.out)
    catch
      util.ShowOutput('onsa://output', split(res.out, "\n") + split(res.err, "\n"))
      throw $'onsa: {what}: onsa の出力を JSON として読めません。onsa://output を見てください'
    endtry
    if type(doc) != v:t_dict
      throw $'onsa: {what}: onsa の出力の形が想定と違います'
    endif
    return doc
  endif
  if status == 2
    throw $'onsa: {what}: ' .. FirstLines(res.err, res.out)
  endif
  util.ShowOutput('onsa://output', [$'終了コード {status}', ''] + split(res.out, "\n") + split(res.err, "\n"))
  throw $'onsa: {what}: 想定外の終了（終了コード {status}）。onsa://output を見てください'
enddef

def FirstLines(err: string, out: string): string
  var lines = split(err, "\n")->filter((_, l) => l !~ '^\s*$')
  if empty(lines)
    lines = split(out, "\n")->filter((_, l) => l !~ '^\s*$')
  endif
  if empty(lines)
    return '失敗しました'
  endif
  return join(lines[: 2], ' / ')
enddef

# ---------------------------------------------------------------------------
# 位置の変換（§4.3.5）

# ファイルの行（読み込まれていればバッファから、なければディスクから）
export def FileLines(path: string): list<string>
  const b = util.BufNr(path)
  if b > 0 && bufloaded(b)
    return getbufline(b, 1, '$')
  endif
  if filereadable(path)
    return readfile(path)
  endif
  return []
enddef

# 文字（Unicode のスカラー値）で数えた 1 始まりの列を、バイトの 1 始まりの列にする
export def CharToByteCol(line: string, col: number): number
  if col <= 1
    return 1
  endif
  const b = byteidxcomp(line, col - 1)
  return b < 0 ? strlen(line) + 1 : b + 1
enddef

# span の始まり・終わりを、ファイルの行に合わせてバイトの位置にする
export def ByteSpan(lines: list<string>, span: dict<any>): dict<number>
  const n = len(lines)
  var [l1, c1, l2, c2] = [span.line, span.col, span.end_line, span.end_col]
  var b1: number
  var b2: number
  if n == 0
    return {lnum: 1, col: 1, end_lnum: 1, end_col: 1}
  endif
  if l1 > n
    [l1, b1] = [n, strlen(lines[n - 1]) + 1]
  else
    b1 = CharToByteCol(lines[l1 - 1], c1)
  endif
  if l2 > n
    [l2, b2] = [n, strlen(lines[n - 1]) + 1]
  else
    b2 = CharToByteCol(lines[l2 - 1], c2)
  endif
  return {lnum: l1, col: b1, end_lnum: l2, end_col: b2}
enddef

# ---------------------------------------------------------------------------
# quickfix（§4.3.6）

export def Summary(d: dict<any>): string
  const n = len(get(d, 'fixes', []))
  return $'[{d.code}] {d.message}' .. (n > 0 ? $' (fix: {n})' : '')
enddef

# 診断を quickfix の項目にする。root はパッケージのルート、base は file を解く基準（既定は root）。
export def ToQfItems(root: string, diags: list<dict<any>>, base: string = ''): list<dict<any>>
  const b = base == '' ? root : base
  var cache: dict<list<string>> = {}
  var items: list<dict<any>> = []
  for d in diags
    const path = ResolveFile(b, d.span.file)
    if !has_key(cache, path)
      cache[path] = FileLines(path)
    endif
    const pos = ByteSpan(cache[path], d.span)
    items->add({filename: path, lnum: pos.lnum, col: pos.col, end_lnum: pos.end_lnum,
      end_col: pos.end_col, text: Summary(d), type: 'E', user_data: d})
    for note in get(d, 'notes', [])
      var npath = path
      var npos = pos
      if type(get(note, 'span', v:none)) == v:t_dict
        npath = ResolveFile(b, note.span.file)
        if !has_key(cache, npath)
          cache[npath] = FileLines(npath)
        endif
        npos = ByteSpan(cache[npath], note.span)
      endif
      items->add({filename: npath, lnum: npos.lnum, col: npos.col, text: '  note: ' .. note.message, type: ''})
    endfor
  endfor
  return items
enddef

export def ResolveFile(base: string, file: string): string
  return file =~ '^/' ? file : base .. '/' .. file
enddef

# 題名 title の quickfix に items を入れる。今のリストが同じ題名なら置き換え、違えば足す。
export def SetQf(title: string, items: list<dict<any>>)
  const cur = getqflist({title: 0}).title
  if cur == title
    setqflist([], 'r', {title: title, items: items})
  else
    setqflist([], ' ', {title: title, items: items})
  endif
  if !util.Get('onsa_open_quickfix', 1)
    return
  endif
  const prev = win_getid()
  if empty(items)
    if getqflist({title: 0}).title == title
      cclose
    endif
  else
    botright cwindow
  endif
  win_gotoid(prev)
enddef

# ---------------------------------------------------------------------------
# サインと範囲の強調（§4.3.6）

hi def link OnsaErrorSign ErrorMsg
hi def link OnsaErrorRange SpellBad
sign_define('OnsaError', {text: '>>', texthl: 'OnsaErrorSign'})
if empty(prop_type_get('onsa_error'))
  prop_type_add('onsa_error', {highlight: 'OnsaErrorRange', priority: 10})
endif

var marked_bufs: list<number> = []
# パッケージのルート → 最後の診断（あとで開いたファイルにもサインを付けるため）
var last_marks: dict<list<dict<any>>> = {}

export def PlaceSigns(root: string, diags: list<dict<any>>)
  ClearSigns(root)
  last_marks[root] = diags
  if !util.Get('onsa_signs', 1)
    return
  endif
  for d in diags
    MarkOne(root, d)
  endfor
enddef

def MarkOne(root: string, d: dict<any>)
  const path = ResolveFile(root, d.span.file)
  const b = util.BufNr(path)
  if b <= 0 || !bufloaded(b)
    return
  endif
  const pos = ByteSpan(getbufline(b, 1, '$'), d.span)
  sign_place(0, 'onsa', 'OnsaError', b, {lnum: pos.lnum})
  try
    if pos.lnum == pos.end_lnum && pos.col == pos.end_col
      prop_add(pos.lnum, pos.col, {bufnr: b, type: 'onsa_error', length: 0})
    else
      prop_add(pos.lnum, pos.col, {bufnr: b, type: 'onsa_error', end_lnum: pos.end_lnum, end_col: pos.end_col})
    endif
  catch
    # 範囲がバッファに合わない（ファイルが変わった）ときは強調だけ諦める
  endtry
  if index(marked_bufs, b) < 0
    marked_bufs->add(b)
  endif
enddef

export def ClearSigns(root: string = '')
  for b in marked_bufs
    if bufexists(b)
      sign_unplace('onsa', {buffer: b})
      if bufloaded(b)
        prop_remove({type: 'onsa_error', bufnr: b, all: true})
      endif
    endif
  endfor
  marked_bufs = []
  if root != '' && has_key(last_marks, root)
    remove(last_marks, root)
  endif
enddef

# 後から開いたファイルに、最後の検査のサインを付ける（BufWinEnter から呼ぶ）
export def MarkOpened(path: string)
  if !util.Get('onsa_signs', 1)
    return
  endif
  const b = util.BufNr(path)
  if b <= 0 || index(marked_bufs, b) >= 0
    return
  endif
  for [root, diags] in items(last_marks)
    if util.IsUnder(path, root)
      for d in diags
        if ResolveFile(root, d.span.file) == path
          MarkOne(root, d)
        endif
      endfor
    endif
  endfor
enddef

augroup onsa_diag_signs
  autocmd!
  autocmd BufWinEnter *.onsa onsa#diag#MarkOpened(expand('<afile>:p'))
augroup END

# ---------------------------------------------------------------------------
# 文字の表示

# CLI のテキストの出力と同じ形の 1 行目: file:line:col: error[CODE]: message
export def FormatLine(d: dict<any>): string
  return $'{d.span.file}:{d.span.line}:{d.span.col}: error[{d.code}]: {d.message}'
enddef

# 見えない文字を見える形にする（改行は ␊、タブは →）
export def Visible(s: string): string
  return s->substitute("\n", '␊', 'g')->substitute("\t", '→', 'g')
enddef

# 編集の説明（§7.2.3）: 挿入・削除・置き換え
export def EditDesc(root: string, e: dict<any>, cache: dict<list<string>> = {}): string
  const path = ResolveFile(root, e.span.file)
  if !has_key(cache, path)
    cache[path] = FileLines(path)
  endif
  const old = SpanText(cache[path], e.span)
  const loc = $'{e.span.file}:{e.span.line}:{e.span.col}'
  const new = Visible(e.replace)
  if old == ''
    return $'{loc}  `{new}` を挿入'
  elseif e.replace == ''
    return $'{loc}  `{Visible(old)}` を削除'
  endif
  return $'{loc}  `{Visible(old)}` を `{new}` に置き換え'
enddef

# span の範囲の文字列
export def SpanText(lines: list<string>, span: dict<any>): string
  if empty(lines)
    return ''
  endif
  const pos = ByteSpan(lines, span)
  if pos.lnum == pos.end_lnum
    return strpart(lines[pos.lnum - 1], pos.col - 1, pos.end_col - pos.col)
  endif
  var parts = [strpart(lines[pos.lnum - 1], pos.col - 1)]
  for l in range(pos.lnum + 1, pos.end_lnum - 1)
    parts->add(lines[l - 1])
  endfor
  parts->add(strpart(lines[pos.end_lnum - 1], 0, pos.end_col - 1))
  return join(parts, "\n")
enddef

# ---------------------------------------------------------------------------
# テキストの出力の診断（--json の無い fmt・build）

# `<file>:<line>:<col>: error[<code>]: <message>` の行を、JSON の診断と同じ形にする。
# file は base からの相対か絶対。列は文字で数えたもの。
export def ParseText(text: string, base: string): list<dict<any>>
  var out: list<dict<any>> = []
  for l in split(text, "\n")
    const m = matchlist(l, '^\(.\{-1,}\):\(\d\+\):\(\d\+\): error\[\(\w\+\)\]: \(.*\)$')
    if empty(m)
      continue
    endif
    const line = str2nr(m[2])
    const col = str2nr(m[3])
    out->add({code: m[4], message: m[5],
      span: {file: ResolveFile(base, m[1]), line: line, col: col, end_line: line, end_col: col + 1},
      fixes: [], notes: []})
  endfor
  return out
enddef
