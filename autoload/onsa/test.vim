vim9script
# :Onsa test（SPEC.md §7.6）

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'

const outname = 'onsa://test'

# :Onsa test [--file] [{フィルタ}]
export def Command(args: string)
  var rest = args
  var file_only = false
  const m = matchlist(rest, '^\s*--file\%(\s\+\|$\)\(.*\)$')
  if !empty(m)
    file_only = true
    rest = m[1]
  endif
  const filter = trim(rest)
  const pkg = util.FindPackage()
  const path = file_only ? util.CurrentOnsaFile(pkg) : util.PathArg(pkg)
  util.Autowrite(pkg)
  var cmd = ['test', '--json']
  if filter != ''
    cmd += ['--filter', filter]
  endif
  cmd->add(path)
  job.Onsa('test', cmd, pkg.root, (res) => {
    Report(pkg, res)
  }, {label: 'test'})
enddef

def Report(pkg: dict<any>, res: dict<any>)
  const doc = diag.ParseJson(res, 'onsa test')
  var diags: list<dict<any>> = get(doc, 'diagnostics', [])
  const tests: list<dict<any>> = get(doc, 'tests', [])
  if !empty(diags)
    diag.SetQf('Onsa check', diag.ToQfItems(pkg.root, diags))
    diag.PlaceSigns(pkg.root, diags)
    const with_fix = len(copy(diags)->filter((_, d) => !empty(get(d, 'fixes', []))))
    throw $'onsa: onsa test: 検査の誤りがあるためテストを走らせませんでした（{len(diags)} 件、修正候補あり {with_fix} 件。:Onsa fix で修正できます）'
  endif
  if empty(tests)
    util.Info('onsa test: テストがありません')
    return
  endif
  var lines: list<string> = []
  var qf: list<dict<any>> = []
  var passed = 0
  var failed = 0
  for t in tests
    const name = FullName(t.module, t.name)
    if t.status == 'ok'
      passed += 1
      lines->add($'test {name} ok')
      continue
    endif
    failed += 1
    const f = get(t, 'failure', {})
    const msg_lines = split(get(f, 'message', ''), "\n", 1)
    if empty(f) || type(get(f, 'span', v:none)) != v:t_dict
      lines->add($'test {name} failed: {get(msg_lines, 0, "")}')
      continue
    endif
    # 失敗の位置: std の外で最も内の位置（spec/tools.md §4）
    var span: dict<any> = f.span
    if span.file =~ '^std/' || span.file =~ '^<std>'
      for c in get(f, 'calls', [])
        if c.span.file !~ '^std/' && c.span.file !~ '^<std>'
          span = c.span
          break
        endif
      endfor
    endif
    lines->add($'test {name} failed at {span.file}:{span.line}: {msg_lines[0]}')
    for l in msg_lines[1 :]
      lines->add('    ' .. l)
    endfor
    var extra = ''
    if has_key(f, 'left') && has_key(f, 'right')
      lines->add($'    left: {f.left}')
      lines->add($'    right: {f.right}')
      extra = $'（left: {f.left}, right: {f.right}）'
    endif
    var items = diag.ToQfItems(pkg.root, [{code: 'test', message: '', span: span, fixes: [], notes: []}])
    var item = items[0]
    item.text = $'failed: {name} {msg_lines[0]}{extra}'
    qf->add(item)
  endfor
  lines->add($'{passed} passed, {failed} failed')
  const w = util.ShowOutput(outname, lines)
  win_execute(w, 'call clearmatches() | call matchadd("DiffAdd", " ok$") | call matchadd("ErrorMsg", " failed\\( at\\|:\\)")')
  diag.SetQf('Onsa test', qf)
  if failed > 0
    util.Warn($'onsa test: {passed} passed, {failed} failed')
  else
    util.Info($'onsa test: {passed} passed')
  endif
enddef

# テストの完全な名前（spec §11.8）: モジュールの経路 + 空白 + 名前を文字列のリテラルにしたもの
export def FullName(module: string, name: string): string
  const quoted = name->substitute('\\', '\\\\', 'g')->substitute('"', '\\"', 'g')
    ->substitute('{', '{{', 'g')->substitute('}', '}}', 'g')
  return $'{module} "{quoted}"'
enddef

# 補完用: パッケージのテストの完全な名前
export def TestNames(): list<string>
  const pkg = util.FindPackage()
  var out: list<string> = []
  for rel in util.CollectFiles(pkg)
    const path = pkg.single ? pkg.file : pkg.root .. '/' .. rel
    const module = util.ModulePath(path, pkg)
    for l in diag.FileLines(path)
      const m = matchlist(l, '^\s*test\s\+"\(\%([^"\\]\|\\.\)*\)"\s*{')
      if !empty(m)
        out->add($'{module} "{m[1]}"')
      endif
    endfor
  endfor
  return out
enddef
