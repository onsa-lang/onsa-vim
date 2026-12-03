vim9script
# 修正候補の編集の適用と取り消し（SPEC.md §7.2.4、§7.2.5）。
#
# 一つの候補の編集を、ファイルごとにまとめて当てる。読み込まれているファイルはバッファを
# 書き換えて保存し（利用者が undo でも戻せる）、読み込まれていないファイルはディスクの内容を
# 直接書き換える。当てる前の内容を控えとして返し、取り消しに使う。

import autoload 'onsa/util.vim'
import autoload 'onsa/diag.vim'

# ---------------------------------------------------------------------------
# 純粋な関数: 行のリストに編集を当てる

# lines（行のリスト）に edits（{span, replace}）を当てた新しいリストを返す。
# 列は文字で数えた 1 始まり、end は含まない。編集は重ならない前提で、後ろから当てる。
# lines の末尾の '' は「最後の改行の後ろ」を表す（ファイルの末尾への挿入のため）。
export def ApplyToLines(lines: list<string>, edits: list<dict<any>>): list<string>
  var out = copy(lines)
  const sorted = copy(edits)->sort((a, b) =>
    a.span.line != b.span.line ? b.span.line - a.span.line : b.span.col - a.span.col)
  for e in sorted
    const s = e.span
    while len(out) < s.end_line
      out->add('')
    endwhile
    const first = out[s.line - 1]
    const last = out[s.end_line - 1]
    const b1 = diag.CharToByteCol(first, s.col) - 1
    const b2 = diag.CharToByteCol(last, s.end_col) - 1
    const text = strpart(first, 0, b1) .. e.replace .. strpart(last, b2)
    out = slice(out, 0, s.line - 1) + split(text, "\n", 1) + slice(out, s.end_line)
  endfor
  return out
enddef

# ---------------------------------------------------------------------------
# ファイルの内容の読み書き（バッファかディスク）

# {kind: 'buf'|'disk', bufnr, lines}。lines は末尾の改行を '' で表す形。
export def ReadContent(path: string): dict<any>
  const b = util.BufNr(path)
  if b > 0 && bufloaded(b)
    var lines = getbufline(b, 1, '$')
    const sentinel = getbufvar(b, '&eol') || getbufvar(b, '&fixeol')
    if sentinel
      lines->add('')
    endif
    return {kind: 'buf', bufnr: b, lines: lines, sentinel: sentinel}
  endif
  if !filereadable(path)
    throw $'onsa: ファイルを読めません: {path}'
  endif
  return {kind: 'disk', bufnr: -1, lines: readfile(path, 'b'), sentinel: false}
enddef

# 内容を書き戻す。バッファは変わった範囲だけを置き換えて保存する。
export def WriteContent(path: string, content: dict<any>, lines: list<string>)
  if content.kind == 'disk'
    writefile(lines, path, 'b')
    return
  endif
  const b: number = content.bufnr
  var new = copy(lines)
  if content.sentinel && !empty(new) && new[-1] == '' && len(new) > 1
    new = new[: -2]
  endif
  ReplaceBufferLines(b, new)
  util.WriteBuffer(b)
enddef

# バッファの行を new にする。共通の前後を残し、変わった範囲だけを置き換える。
export def ReplaceBufferLines(b: number, new: list<string>)
  const old = getbufline(b, 1, '$')
  var top = 0
  while top < len(old) && top < len(new) && old[top] == new[top]
    top += 1
  endwhile
  if top == len(old) && top == len(new)
    return
  endif
  var bottom = 0
  while bottom < len(old) - top && bottom < len(new) - top
      && old[len(old) - 1 - bottom] == new[len(new) - 1 - bottom]
    bottom += 1
  endwhile
  const old_mid = len(old) - top - bottom
  const new_mid = new[top : len(new) - bottom - 1]
  const was_modifiable = getbufvar(b, '&modifiable')
  setbufvar(b, '&modifiable', 1)
  # 置き換える範囲: old の top+1 .. top+old_mid 行
  const n = min([old_mid, len(new_mid)])
  if n > 0
    setbufline(b, top + 1, new_mid[: n - 1])
  endif
  if old_mid > len(new_mid)
    deletebufline(b, top + n + 1, top + old_mid)
  elseif len(new_mid) > old_mid
    appendbufline(b, top + n, new_mid[n :])
  endif
  setbufvar(b, '&modifiable', was_modifiable)
enddef

# ---------------------------------------------------------------------------
# 候補の適用と取り消し

# 候補 fix（{title, edits}）を root のパッケージに当てる。控え（ファイルごとの前後の内容）を返す。
export def ApplyFix(root: string, fix: dict<any>): list<dict<any>>
  var by_file: dict<list<dict<any>>> = {}
  for e in fix.edits
    const path = diag.ResolveFile(root, e.span.file)
    if !has_key(by_file, path)
      by_file[path] = []
    endif
    by_file[path]->add(e)
  endfor
  # 先に全て読んで計算し、それから書く（途中で失敗して一部だけ当たるのを減らす）
  var plan: list<dict<any>> = []
  for [path, edits] in items(by_file)
    const content = ReadContent(path)
    plan->add({path: path, content: content, before: content.lines,
      after: ApplyToLines(content.lines, edits)})
  endfor
  for p in plan
    WriteContent(p.path, p.content, p.after)
  endfor
  return plan->mapnew((_, p) => ({path: p.path, before: p.before, after: p.after}))
enddef

# 控えで取り消す。当てた後にさらに変わったファイルがあれば例外（何も戻さない）。
export def Undo(snapshot: list<dict<any>>)
  var plan: list<dict<any>> = []
  for s in snapshot
    const content = ReadContent(s.path)
    if Normalize(content.lines) != Normalize(s.after)
      throw $'onsa: {fnamemodify(s.path, ":t")} が当てた後に変わっているため、取り消せません'
    endif
    plan->add({path: s.path, content: content, before: s.before})
  endfor
  for p in plan
    WriteContent(p.path, p.content, p.before)
  endfor
enddef

# 末尾の改行の表し方の違い（バッファの eol とディスク）を比べるときにそろえる
def Normalize(lines: list<string>): list<string>
  var l = copy(lines)
  while !empty(l) && l[-1] == ''
    l = l[: -2]
  endwhile
  return l
enddef
