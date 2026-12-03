vim9script
# :Onsa check（SPEC.md §7.1）と、他のコマンドが使う検査。

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'

# パッケージのルート → 最後の検査の結果 {diags, time, stamps: {経路: {tick, mtime}}}
var last: dict<dict<any>> = {}

# :Onsa check [--file]
export def Command(args: string)
  const file_only = args =~ '\%(^\|\s\)--file\%(\s\|$\)'
  if substitute(args, '--file', '', 'g') !~ '^\s*$'
    throw 'onsa: 使い方: :Onsa check [--file]'
  endif
  const pkg = util.FindPackage()
  const path = file_only ? util.CurrentOnsaFile(pkg) : util.PathArg(pkg)
  util.Autowrite(pkg)
  Check(pkg, path, (diags) => {
    Report(diags)
  })
enddef

export def Report(diags: list<dict<any>>)
  if empty(diags)
    util.Info('onsa check: 問題なし')
    return
  endif
  const with_fix = len(copy(diags)->filter((_, d) => !empty(get(d, 'fixes', []))))
  util.Warn($'onsa check: {len(diags)} 件（修正候補あり {with_fix} 件）。:Onsa fix で修正できます')
enddef

# 検査して、quickfix とサインを更新し、診断をコールバックに渡す。
# path を省くとパッケージ全体。
export def Check(pkg: dict<any>, path: string, Callback: func(list<dict<any>>), opts: dict<any> = {})
  const target = path == '' ? util.PathArg(pkg) : path
  job.Onsa('check', ['check', '--json', target], pkg.root, (res) => {
    const doc = diag.ParseJson(res, 'onsa check')
    const diags: list<dict<any>> = get(doc, 'diagnostics', [])
    Remember(pkg, diags)
    if !get(opts, 'no_qf', false)
      diag.SetQf('Onsa check', diag.ToQfItems(pkg.root, diags))
    endif
    diag.PlaceSigns(pkg.root, diags)
    Callback(diags)
  }, {label: 'check', quiet: get(opts, 'quiet', false)})
enddef

# 検査の結果と、診断が触れるファイルの状態（古さの確認に使う）を覚える
def Remember(pkg: dict<any>, diags: list<dict<any>>)
  var stamps: dict<dict<any>> = {}
  for d in diags
    var files = [d.span.file]
    for f in get(d, 'fixes', [])
      for e in f.edits
        files->add(e.span.file)
      endfor
    endfor
    for f in files
      const path = diag.ResolveFile(pkg.root, f)
      if !has_key(stamps, path)
        stamps[path] = Stamp(path)
      endif
    endfor
  endfor
  last[pkg.root] = {diags: diags, time: localtime(), stamps: stamps}
enddef

export def Stamp(path: string): dict<any>
  const b = util.BufNr(path)
  return {
    tick: b > 0 && bufloaded(b) ? getbufvar(b, 'changedtick') : -1,
    mtime: getftime(path),
  }
enddef

export def Last(root: string): dict<any>
  return get(last, root, {})
enddef

# 検査の後にファイルが変わったか（§7.2.4 の 1）
export def Changed(root: string, path: string): bool
  const l = Last(root)
  if empty(l) || !has_key(l.stamps, path)
    return true
  endif
  return l.stamps[path] != Stamp(path)
enddef

# 当てたファイルの状態を記録し直す（自分で書き換えたものを「変わった」と見なさないため）
export def Touch(root: string, path: string)
  if has_key(last, root)
    last[root].stamps[path] = Stamp(path)
  endif
enddef
