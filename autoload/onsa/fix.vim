vim9script
# :Onsa fix（SPEC.md §7.2）: 診断の一覧と修正候補の選択、適用、取り消し、auto fix。

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'
import autoload 'onsa/edit.vim'
import autoload 'onsa/check.vim'
import autoload 'onsa/fmt.vim'

const bufname = 'onsa://fix'

# 画面の状態
var S: dict<any> = {
  pkg: {},          # パッケージ
  diags: [],        # 今の診断
  map: {},          # 行番号 → {d: 診断の番号, f: 候補の番号（-1 は診断の行）}
  history: [],      # 当てた候補の控え {snap, title}（取り消し用）
  log: [],          # auto fix の進み具合
  busy: false,      # 検査中
  auto: {running: false, count: 0, seen: {}},
  src_win: -1,      # 元のウィンドウ
  preview_match: -1,
}
# 診断が 0 件になったときに続ける処理（run と render から入ったとき）
var continuation: list<func()> = []

# ---------------------------------------------------------------------------
# 入口

# :Onsa fix [--auto]
export def Command(args: string)
  const auto = args =~ '\%(^\|\s\)--auto\%(\s\|$\)'
  if substitute(args, '--auto', '', 'g') !~ '^\s*$'
    throw 'onsa: 使い方: :Onsa fix [--auto]'
  endif
  const pkg = util.FindPackage()
  util.Autowrite(pkg)
  continuation = []
  RememberSource()
  check.Check(pkg, '', (diags) => {
    if empty(diags)
      util.Info('診断はありません')
      CloseWindow()
      return
    endif
    Begin(pkg, diags, auto)
  })
enddef

# run・render から: 診断の一覧を開き、0 件になったら Cont を呼ぶ
export def Start(pkg: dict<any>, diags: list<dict<any>>, auto: bool, Cont: func())
  continuation = [Cont]
  RememberSource()
  Begin(pkg, diags, auto)
enddef

def RememberSource()
  if !get(b:, 'onsa_plugin_buffer', false) && &buftype == ''
    S.src_win = win_getid()
  endif
enddef

def Begin(pkg: dict<any>, diags: list<dict<any>>, auto: bool)
  if empty(S.pkg) || S.pkg.root != pkg.root
    S.history = []
  endif
  S.pkg = pkg
  S.diags = diags
  S.log = []
  S.busy = false
  S.auto = {running: false, count: 0, seen: {}}
  OpenWindow()
  Render()
  if auto
    AutoStart()
  endif
enddef

# ---------------------------------------------------------------------------
# 画面

def OpenWindow()
  const b = util.PluginBuffer(bufname)
  const wins = win_findbuf(b)
  if !empty(wins)
    win_gotoid(wins[0])
    return
  endif
  botright split
  execute $'resize {util.Get("onsa_fix_height", 15)}'
  execute $'buffer {b}'
  setlocal nonumber norelativenumber nolist nowrap cursorline winfixheight
  setlocal filetype=onsafix
  if !get(b:, 'onsa_fix_maps', false)
    b:onsa_fix_maps = true
    nnoremap <buffer> <silent> <CR> <ScriptCmd>OnEnter()<CR>
    for n in range(1, 9)
      execute $'nnoremap <buffer> <silent> {n} <ScriptCmd>OnNumber({n})<CR>'
    endfor
    nnoremap <buffer> <silent> a <ScriptCmd>job.Guard(AutoStart)<CR>
    nnoremap <buffer> <silent> u <ScriptCmd>job.Guard(Undo)<CR>
    nnoremap <buffer> <silent> r <ScriptCmd>job.Guard(Recheck)<CR>
    nnoremap <buffer> <silent> K <ScriptCmd>job.Guard(Explain)<CR>
    nnoremap <buffer> <silent> p <ScriptCmd>job.Guard(Preview)<CR>
    nnoremap <buffer> <silent> q <ScriptCmd>CloseWindow()<CR>
    nnoremap <buffer> <silent> <C-c> <ScriptCmd>job.Guard(StopAuto)<CR>
    augroup onsa_fix_preview
      autocmd! * <buffer>
      autocmd CursorMoved <buffer> PreviewSpan()
      autocmd BufWinLeave <buffer> ClearPreview()
    augroup END
  endif
enddef

def FixBuffer(): number
  return util.FindPluginBuffer(bufname)
enddef

def CloseWindow()
  S.auto.running = false
  ClearPreview()
  const b = FixBuffer()
  if b < 0
    return
  endif
  for w in win_findbuf(b)
    if winnr('$') > 1
      win_execute(w, 'close')
    endif
  endfor
enddef

def Render()
  const b = FixBuffer()
  if b < 0
    return
  endif
  var diags: list<dict<any>> = S.diags
  const one = len(copy(diags)->filter((_, d) => len(d.fixes) == 1))
  const many = len(copy(diags)->filter((_, d) => len(d.fixes) > 1))
  const none = len(diags) - one - many
  const name = S.pkg.name == '' ? fnamemodify(S.pkg.root, ':t') : S.pkg.name
  var lines = [
    $'Onsa fix: {name}   診断 {len(diags)} 件（候補 1 つ: {one} / 複数: {many} / なし: {none}）' .. (S.busy ? '  検査中…' : ''),
    '<CR> 当てる・移動   1-9 候補を当てる   a 自動修正   u 取り消し   r 再検査   p 差分   K 説明   q 閉じる',
  ]
  lines += S.log
  lines->add('')
  var map: dict<dict<number>> = {}
  var cache: dict<list<string>> = {}
  var i = 0
  for d in diags
    map[string(len(lines) + 1)] = {d: i, f: -1}
    lines->add($'[{i + 1}/{len(diags)}] {d.span.file}:{d.span.line}:{d.span.col}  {d.code}  {d.message}')
    if type(get(d, 'found', v:none)) == v:t_string
      lines->add('      found: ' .. diag.Visible(d.found))
    endif
    for note in get(d, 'notes', [])
      lines->add('      note: ' .. note.message)
    endfor
    if empty(d.fixes)
      lines->add('      （修正候補なし）')
    endif
    var j = 0
    for fx in d.fixes
      map[string(len(lines) + 1)] = {d: i, f: j}
      lines->add($'  ({j + 1}) {fx.title}')
      for e in fx.edits
        map[string(len(lines) + 1)] = {d: i, f: j}
        lines->add('        ' .. diag.EditDesc(S.pkg.root, e, cache))
      endfor
      j += 1
    endfor
    i += 1
  endfor
  S.map = map
  # 描き直しの前のカーソルの診断を覚えておき、同じ番号の診断に戻す
  const wins = win_findbuf(b)
  const old = empty(wins) ? {} : EntryAt(line('.', wins[0]))
  setbufvar(b, '&modifiable', 1)
  deletebufline(b, 1, '$')
  setbufline(b, 1, lines)
  setbufvar(b, '&modifiable', 0)
  setbufvar(b, '&modified', 0)
  if !empty(wins)
    var target = FirstDiagLine()
    if !empty(old) && old.d >= 0
      const want = min([old.d, len(diags) - 1])
      for [lnum, e] in items(map)
        if e.d == want && e.f == -1
          target = str2nr(lnum)
        endif
      endfor
    endif
    win_execute(wins[0], $'call cursor({target}, 1)')
  endif
  redraw
enddef

def FirstDiagLine(): number
  var best = 0
  for [lnum, e] in items(S.map)
    if e.f == -1 && (best == 0 || str2nr(lnum) < best)
      best = str2nr(lnum)
    endif
  endfor
  return best == 0 ? 1 : best
enddef

# 行に対応する項目。候補の説明の行でなければ、上の一番近い項目。無ければ {}。
def EntryAt(lnum: number): dict<number>
  var l = lnum
  while l >= 1
    if has_key(S.map, string(l))
      return S.map[string(l)]
    endif
    l -= 1
  endwhile
  return {}
enddef

# ---------------------------------------------------------------------------
# キーの処理

def OnEnter()
  const e = EntryAt(line('.'))
  if empty(e)
    return
  endif
  if e.f >= 0
    job.Guard(() => Apply(e.d, e.f))
  else
    Jump(e.d)
  endif
enddef

def OnNumber(n: number)
  const e = EntryAt(line('.'))
  if empty(e)
    return
  endif
  if n > len(S.diags[e.d].fixes)
    util.Warn($'候補 ({n}) はありません')
    return
  endif
  job.Guard(() => Apply(e.d, n - 1))
enddef

# 元のウィンドウで診断の位置へ移る
def Jump(d: number)
  const dg = S.diags[d]
  const path = diag.ResolveFile(S.pkg.root, dg.span.file)
  const pos = diag.ByteSpan(diag.FileLines(path), dg.span)
  if !win_gotoid(S.src_win)
    execute 'aboveleft new'
    S.src_win = win_getid()
  endif
  if util.Abs(expand('%:p')) != path
    execute 'edit ' .. fnameescape(path)
  endif
  cursor(pos.lnum, pos.col)
  normal! zv
enddef

hi def link OnsaFixPreview Search

# カーソルの診断の範囲を、元のウィンドウで強調する（§7.2.3）
def PreviewSpan()
  ClearPreview()
  if !util.Get('onsa_fix_preview', 1) || !win_id2win(S.src_win)
    return
  endif
  const e = EntryAt(line('.'))
  if empty(e) || e.d >= len(S.diags)
    return
  endif
  const dg = S.diags[e.d]
  const path = diag.ResolveFile(S.pkg.root, dg.span.file)
  const b = winbufnr(S.src_win)
  if util.Abs(bufname(b)) != path
    return
  endif
  const pos = diag.ByteSpan(getbufline(b, 1, '$'), dg.span)
  var spans: list<list<number>> = []
  for l in range(pos.lnum, pos.end_lnum)
    const text = get(getbufline(b, l), 0, '')
    const c1 = l == pos.lnum ? pos.col : 1
    const c2 = l == pos.end_lnum ? pos.end_col : strlen(text) + 1
    spans->add([l, c1, max([c2 - c1, 1])])
  endfor
  S.preview_match = matchaddpos('OnsaFixPreview', spans, 20, -1, {window: S.src_win})
  win_execute(S.src_win, $'call cursor({pos.lnum}, {pos.col}) | normal! zv')
enddef

def ClearPreview()
  if S.preview_match > 0 && win_id2win(S.src_win) > 0
    silent! matchdelete(S.preview_match, S.src_win)
  endif
  S.preview_match = -1
enddef

# ---------------------------------------------------------------------------
# 適用・再検査・取り消し（§7.2.4、§7.2.5）

# 候補を当ててよいか（検査の後に、触れるファイルが変わっていないか）
def IsStale(d: number, f: number): bool
  const dg = S.diags[d]
  var paths = [diag.ResolveFile(S.pkg.root, dg.span.file)]
  for e in dg.fixes[f].edits
    paths->add(diag.ResolveFile(S.pkg.root, e.span.file))
  endfor
  for p in uniq(sort(paths))
    if check.Changed(S.pkg.root, p)
      return true
    endif
  endfor
  if type(get(dg, 'found', v:none)) == v:t_string
    const path = diag.ResolveFile(S.pkg.root, dg.span.file)
    if diag.SpanText(diag.FileLines(path), dg.span) != dg.found
      return true
    endif
  endif
  return false
enddef

def Apply(d: number, f: number)
  if S.busy
    util.Warn('検査中です。終わってから当ててください')
    return
  endif
  if IsStale(d, f)
    util.Warn('ファイルが変わったので検査し直しました')
    Recheck()
    return
  endif
  ApplyNow(d, f)
  Recheck()
enddef

def ApplyNow(d: number, f: number)
  const fx = S.diags[d].fixes[f]
  fmt.Suspend(true)
  try
    const snap = edit.ApplyFix(S.pkg.root, fx)
    S.history->add({snap: snap, title: fx.title})
  finally
    fmt.Suspend(false)
  endtry
enddef

def Recheck()
  S.busy = true
  Render()
  check.Check(S.pkg, '', (diags) => {
    S.busy = false
    S.diags = diags
    if empty(diags)
      Finish()
      return
    endif
    if FixBuffer() >= 0 && !empty(win_findbuf(FixBuffer()))
      Render()
    endif
    if S.auto.running
      AutoStep()
    endif
  }, {quiet: true})
enddef

def Finish()
  const auto_count: number = S.auto.count
  const was_auto: bool = S.auto.running
  S.auto.running = false
  CloseWindow()
  if was_auto
    util.Info($'自動修正: {auto_count} 件を当て、全ての診断が解消しました')
  else
    util.Info('全ての診断が解消しました')
  endif
  if !empty(continuation)
    const Cont = continuation[0]
    continuation = []
    job.Guard(Cont)
  endif
enddef

def Undo()
  if empty(S.history)
    util.Info('取り消すものがありません')
    return
  endif
  const h = remove(S.history, -1)
  fmt.Suspend(true)
  try
    edit.Undo(h.snap)
  catch
    S.history->add(h)
    throw v:exception
  finally
    fmt.Suspend(false)
  endtry
  util.Info($'取り消しました: {h.title}')
  Recheck()
enddef

# ---------------------------------------------------------------------------
# auto fix（§7.2.6）

def AutoStart()
  if S.busy
    util.Warn('検査中です')
    return
  endif
  S.auto = {running: true, count: 0, seen: {}}
  S.log = []
  AutoStep()
enddef

def AutoStep()
  if !S.auto.running
    return
  endif
  var diags: list<dict<any>> = S.diags
  const max: number = util.Get('onsa_fix_auto_max', 50)
  var target = -1
  var i = 0
  for d in diags
    if len(d.fixes) == 1
      target = i
      break
    endif
    i += 1
  endfor
  if target < 0
    AutoStop('候補が一つだけの診断がありません。残りは選んで当ててください')
    return
  endif
  if S.auto.count >= max
    AutoStop($'回数の上限（{max} 回）に達しました')
    return
  endif
  const dg = diags[target]
  const key = json_encode([dg.code, dg.span, dg.fixes[0].edits])
  if has_key(S.auto.seen, key)
    AutoStop('同じ修正を繰り返しています（循環）')
    return
  endif
  S.auto.seen[key] = true
  if IsStale(target, 0)
    AutoStop('ファイルが変わりました')
    return
  endif
  ApplyNow(target, 0)
  S.auto.count += 1
  S.log->add($'自動修正 {S.auto.count}: {dg.code} {dg.span.file}:{dg.span.line}:{dg.span.col} {dg.fixes[0].title}')
  Recheck()
enddef

def AutoStop(reason: string)
  S.auto.running = false
  S.log->add($'自動修正を止めました（{S.auto.count} 件を当てた）: {reason}')
  Render()
  util.Info($'自動修正: {reason}')
enddef

def StopAuto()
  if S.auto.running
    job.Stop('check')
    S.busy = false
    AutoStop('止めました')
  endif
enddef

# ---------------------------------------------------------------------------
# 説明と差分のポップアップ

def Explain()
  const e = EntryAt(line('.'))
  if empty(e)
    return
  endif
  const code: string = S.diags[e.d].code
  job.Onsa('explain', ['explain', code], S.pkg.root, (res) => {
    const text = res.status == 0 ? res.out : (res.err != '' ? res.err : res.out)
    popup_atcursor(split(text, "\n"), {
      title: $' {code} ', border: [], padding: [0, 1, 0, 1], maxheight: 20, maxwidth: 90,
      moved: 'any', close: 'click', wrap: true})
  }, {label: 'explain', quiet: true})
enddef

def Preview()
  const e = EntryAt(line('.'))
  if empty(e)
    return
  endif
  const dg = S.diags[e.d]
  if empty(dg.fixes)
    util.Info('この診断には修正候補がありません')
    return
  endif
  const fx = dg.fixes[e.f >= 0 ? e.f : 0]
  var by_file: dict<list<dict<any>>> = {}
  for ed in fx.edits
    const path = diag.ResolveFile(S.pkg.root, ed.span.file)
    if !has_key(by_file, path)
      by_file[path] = []
    endif
    by_file[path]->add(ed)
  endfor
  var lines: list<string> = []
  for [path, edits] in items(by_file)
    const before = edit.ReadContent(path).lines
    const after = edit.ApplyToLines(before, edits)
    lines->add('--- ' .. util.Rel(path, S.pkg.root))
    lines += Diff(before, after)
  endfor
  popup_atcursor(lines, {title: $' {fx.title} ', border: [], padding: [0, 1, 0, 1],
    maxheight: 25, maxwidth: 100, moved: 'any', close: 'click'})
enddef

# 変わった範囲だけの簡単な差分（前後 1 行を添える）
def Diff(a: list<string>, b: list<string>): list<string>
  var top = 0
  while top < len(a) && top < len(b) && a[top] == b[top]
    top += 1
  endwhile
  var bottom = 0
  while bottom < len(a) - top && bottom < len(b) - top && a[len(a) - 1 - bottom] == b[len(b) - 1 - bottom]
    bottom += 1
  endwhile
  var out: list<string> = []
  if top > 0
    out->add($'  {top}: {a[top - 1]}')
  endif
  for l in range(top, len(a) - bottom - 1)
    out->add($'- {l + 1}: {a[l]}')
  endfor
  for l in range(top, len(b) - bottom - 1)
    out->add($'+ {l + 1}: {b[l]}')
  endfor
  if bottom > 0
    out->add($'  {len(b) - bottom + 1}: {b[len(b) - bottom]}')
  endif
  return out
enddef

# テスト用: 今の状態
export def State(): dict<any>
  return {diags: S.diags, history: len(S.history), log: S.log, busy: S.busy, auto: S.auto.running}
enddef
