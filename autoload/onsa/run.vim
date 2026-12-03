vim9script
# :Onsa run（SPEC.md §7.4）: インタプリタで main を実行する。
#
# onsa に main を実行するコマンドが無いので、パッケージを一時ディレクトリに写し、main を
# 呼ぶだけのテストを足して、そのテストだけを onsa test で走らせる。元のパッケージには何も
# 書き込まない。

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'
import autoload 'onsa/check.vim'
import autoload 'onsa/fix.vim'

const outname = 'onsa://run'

# :Onsa run
export def Command(args: string)
  if args !~ '^\s*$'
    throw 'onsa: 使い方: :Onsa run（main に引数は渡せません）'
  endif
  const pkg = util.FindPackage()
  util.Autowrite(pkg)
  CheckThen(pkg, () => {
    Exec(pkg)
  })
enddef

# 検査して、診断があれば g:onsa_run_on_error に従って fix に入り、0 件になったら Cont を呼ぶ
# （render も使う）
export def CheckThen(pkg: dict<any>, Cont: func())
  check.Check(pkg, '', (diags) => {
    if empty(diags)
      Cont()
      return
    endif
    const mode = util.Get('onsa_run_on_error', 'fix')
    if mode == 'quickfix'
      check.Report(diags)
      return
    endif
    util.Warn($'診断が {len(diags)} 件あります。直し終えると続けます')
    fix.Start(pkg, diags, mode == 'auto', Cont)
  })
enddef

# main を探す（§7.4.2 の 3、4）。{module, file, result} を返す。
export def FindMain(pkg: dict<any>): dict<any>
  var cands: list<string>
  if pkg.single
    cands = [pkg.file]
  else
    var top = util.CollectFiles(pkg)->filter((_, r) => r !~ '/')->map((_, r) => pkg.root .. '/' .. r)
    # main.onsa を先に
    cands = copy(top)->filter((_, p) => fnamemodify(p, ':t') == 'main.onsa')
      + copy(top)->filter((_, p) => fnamemodify(p, ':t') != 'main.onsa')
  endif
  var found: list<dict<any>> = []
  for path in cands
    const lines = diag.FileLines(path)
    var i = 0
    while i < len(lines)
      const l = lines[i]
      if l =~ '^\s*priv\s\+\%(rt\s\+\)\=fn\s\+main\s*('
        throw $'onsa: {util.Rel(path, pkg.root)} の main は priv なので実行できません。priv を外してください'
      endif
      if l =~ '^\s*\%(pub\s\+\)\=\%(rt\s\+\)\=fn\s\+main\s*('
        # fn main( から本体の { までに -> Result[ があるか
        var head = ''
        var j = i
        while j < len(lines) && j < i + 20
          head ..= lines[j] .. ' '
          if lines[j] =~ '{'
            break
          endif
          j += 1
        endwhile
        head = substitute(head, '{.*$', '', '')
        found->add({file: path, module: util.ModulePath(path, pkg), result: head =~ '->\s*Result\['})
        break
      endif
      i += 1
    endwhile
    if !empty(found) && fnamemodify(path, ':t') == 'main.onsa'
      break
    endif
  endfor
  if empty(found)
    throw 'onsa: main 関数が見つかりません（パッケージのルート直下のファイルに pub fn main() を置いてください）'
  endif
  if len(found) == 1
    return found[0]
  endif
  const choice = inputlist(['main のあるファイルを選んでください:']
    + found->mapnew((i, f) => $'{i + 1}. {util.Rel(f.file, pkg.root)}'))
  if choice < 1 || choice > len(found)
    throw 'onsa: 取りやめました'
  endif
  return found[choice - 1]
enddef

# 足すテストの本文（§7.4.2 の 6）
export def Harness(module: string, result: bool): list<string>
  var lines = [$'use {module}.main', '', 'test "run" {']
  if result
    lines += [
      '  match main() {',
      '    Ok(_) => {},',
      '    Err(_) => panic("main returned Err"),',
      '  }',
    ]
  else
    lines->add('  let _ = main()')
  endif
  lines->add('}')
  return lines
enddef

def Exec(pkg: dict<any>)
  const main = FindMain(pkg)
  const tmp = tempname() .. '_onsa_run'
  const files = util.CopyPackage(pkg, tmp)
  const harness = util.UniqueModule(files, 'onsa_vim_run')
  writefile(Harness(main.module, main.result), $'{tmp}/{harness}.onsa')
  const start = reltime()
  job.Onsa('run', ['test', '--json', '--filter', $'{harness} "run"', tmp], tmp, (res) => {
    try
      Report(pkg, main, harness, res, reltimefloat(reltime(start)))
    finally
      delete(tmp, 'rf')
    endtry
  }, {label: 'run'})
enddef

def Report(pkg: dict<any>, main: dict<any>, harness: string, res: dict<any>, secs: float)
  const doc = diag.ParseJson(res, 'onsa run')
  var diags: list<dict<any>> = get(doc, 'diagnostics', [])
  const hfile = harness .. '.onsa'
  const where = $'{util.Rel(main.file, pkg.root)} の main'
  if !empty(diags)
    const in_harness = copy(diags)->filter((_, d) => d.span.file == hfile)
    const in_source = copy(diags)->filter((_, d) => d.span.file != hfile)
    if !empty(in_source)
      diag.SetQf('Onsa run', diag.ToQfItems(pkg.root, in_source))
    endif
    if !empty(in_harness)
      throw $'onsa: main を実行できません: {in_harness[0].message}'
        .. (in_harness[0].code == 'E0601' ? '（この版では main の効果行に書けるのは Alloc だけです）' : '')
    endif
    throw $'onsa: onsa run: 実行の前の段で {len(in_source)} 件の誤りが出ました（quickfix を見てください）'
  endif
  const tests: list<dict<any>> = get(doc, 'tests', [])
  if empty(tests)
    throw 'onsa: onsa run: テストが走りませんでした'
  endif
  const t = tests[0]
  const time = printf('%.2f 秒', secs)
  if t.status == 'ok'
    util.Info($'onsa run: main は正常に終了しました（{time}）')
    return
  endif
  const f: dict<any> = t.failure
  if f.span.file == hfile && f.message == 'main returned Err'
    util.Warn($'onsa run: main が Err を返しました（{time}）')
    return
  endif
  # 失敗の位置と、呼び出し元（足したテストのものを除く）
  var lines = [$'onsa run: {where}', $'結果: {f.kind}', '  ' .. f.message]
  if has_key(f, 'left') && has_key(f, 'right')
    lines += [$'    left: {f.left}', $'    right: {f.right}']
  endif
  lines->add($'  at {f.span.file}:{f.span.line}:{f.span.col}')
  for c in get(f, 'calls', [])
    if c.span.file != hfile
      lines->add($'  called from {c.span.file}:{c.span.line}:{c.span.col}')
    endif
  endfor
  util.ShowOutput(outname, lines)
  var items = diag.ToQfItems(pkg.root, [{code: f.kind, message: f.message, span: f.span, fixes: [], notes: []}])
  items[0].text = $'main が panic しました: {f.message}'
  diag.SetQf('Onsa run', items)
  util.Warn($'onsa run: main が panic しました: {f.message}（{time}）')
enddef
