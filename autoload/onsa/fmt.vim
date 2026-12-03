vim9script
# :Onsa fmt（SPEC.md §7.5）と、保存のときの自動整形。

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'

# fix が編集を当てている間など、保存のときの自動整形を止める
var suspended = 0

export def Suspend(on: bool)
  suspended += on ? 1 : -1
  if suspended < 0
    suspended = 0
  endif
enddef

# :Onsa fmt [--all]
export def Command(args: string)
  const all = args =~ '\%(^\|\s\)--all\%(\s\|$\)'
  if substitute(args, '--all', '', 'g') !~ '^\s*$'
    throw 'onsa: 使い方: :Onsa fmt [--all]'
  endif
  const pkg = util.FindPackage()
  var files: list<string>
  if all
    files = util.CollectFiles(pkg)->mapnew((_, r) => pkg.single ? pkg.file : pkg.root .. '/' .. r)
  else
    files = [util.CurrentOnsaFile(pkg)]
  endif
  util.Autowrite(pkg)
  Format(pkg, files, true)
enddef

# 保存のとき（plugin/onsa.vim の BufWritePost）
export def OnSave(path: string)
  if suspended > 0 || job.IsRunning('fmt')
    return
  endif
  try
    const pkg = util.FindPackage(path)
    Format(pkg, [path], false)
  catch /^onsa:/
    util.Error(util.ExceptionMessage(v:exception))
  endtry
enddef

def Format(pkg: dict<any>, files: list<string>, verbose: bool)
  job.Onsa('fmt', ['fmt'] + files, pkg.root, (res) => {
    if res.status == 101
      util.ShowOutput('onsa://output', ['onsa の内部エラー（コンパイラの不具合）', ''] + split(res.err, "\n"))
      throw 'onsa: onsa fmt: onsa の内部エラーです（コンパイラの不具合）'
    endif
    # 書き換えたファイルを読み直す（構文の誤りで 2 になっても、他のファイルは書き換わっている）
    var changed = 0
    for f in files
      changed += Reload(f) ? 1 : 0
    endfor
    if res.status == 0
      diag.SetQf('Onsa fmt', [])
      if verbose
        util.Info(changed > 0 ? $'onsa fmt: {changed} 個のファイルを整形しました' : 'onsa fmt: 変更はありません')
      endif
      return
    endif
    const diags = diag.ParseText(res.out, pkg.root)
    if res.status == 2 && !empty(diags)
      diag.SetQf('Onsa fmt', diag.ToQfItems(pkg.root, diags))
      throw 'onsa: onsa fmt: 構文の誤りがあるため整形しませんでした'
    endif
    throw 'onsa: onsa fmt: ' .. (res.err != '' ? split(res.err, "\n")[0] : $'失敗しました（終了コード {res.status}）')
  }, {label: 'fmt', quiet: !verbose})
enddef

# onsa fmt が書き換えたファイルを、ディスクから読み直す（:edit!）。保存し直すと Vim が
# 「読み込んだ後にファイルが変わった」と確かめるので、書かずに読む。'undoreload' により、
# 読み直しは undo で戻せる。表示位置とカーソルは保つ。
def Reload(path: string): bool
  const b = util.BufNr(path)
  if b <= 0 || !bufloaded(b) || getbufvar(b, '&modified')
    return false
  endif
  const changed = readfile(path) != getbufline(b, 1, '$')
  var views: dict<dict<any>> = {}
  for w in win_findbuf(b)
    views[string(w)] = win_execute(w, 'echo string(winsaveview())')->trim()->eval()
  endfor
  if changed
    util.ExecuteIn(b, 'silent edit!')
  else
    # 中身が同じでも時刻が変わっていれば、確かめずに取り込む
    const ar = getbufvar(b, '&autoread')
    setbufvar(b, '&autoread', 1)
    execute $'silent! checktime {b}'
    setbufvar(b, '&autoread', ar)
  endif
  for [w, v] in items(views)
    win_execute(str2nr(w), $'call winrestview({string(v)})')
  endfor
  return changed
enddef
