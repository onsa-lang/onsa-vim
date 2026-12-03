vim9script
# :Onsa init（SPEC.md §7.7）: Onsa のプロジェクトを作る。

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'

# :Onsa init {名前}
export def Command(args: string)
  const name = trim(args)
  if name == '' || name =~ '\s'
    throw 'onsa: 使い方: :Onsa init {名前}'
  endif
  const problem = CheckName(name)
  if problem != ''
    throw $'onsa: パッケージの名前にできません: {problem}'
  endif
  const dir = util.Abs(getcwd() .. '/' .. name)
  if isdirectory(dir) || filereadable(dir)
    throw $'onsa: {dir} は既にあります'
  endif
  # 既存のパッケージの中なら、入れ子のパッケージになることを確かめる
  var parent = getcwd()
  while true
    if filereadable(parent .. '/onsa.toml')
      if confirm($"{parent} のパッケージの中に、入れ子のパッケージを作ります。よいですか？", "&Yes\n&No", 2) != 1
        throw 'onsa: 取りやめました'
      endif
      break
    endif
    const up = fnamemodify(parent, ':h')
    if up == parent
      break
    endif
    parent = up
  endwhile
  const files = Files(name)
  for [rel, lines] in items(files)
    const path = dir .. '/' .. rel
    mkdir(fnamemodify(path, ':h'), 'p')
    writefile(lines, path)
  endfor
  job.Onsa('init', ['check', '--json', dir], dir, (res) => {
    Opened(name, dir, res)
  }, {label: 'init'})
enddef

def Opened(name: string, dir: string, res: dict<any>)
  const doc = diag.ParseJson(res, 'onsa init')
  const main = dir .. '/main.onsa'
  if filereadable(main)
    execute 'edit ' .. fnameescape(main)
  endif
  execute 'tcd ' .. fnameescape(dir)
  const diags: list<dict<any>> = get(doc, 'diagnostics', [])
  if !empty(diags)
    diag.SetQf('Onsa check', diag.ToQfItems(dir, diags))
    util.Warn($'Onsa のプロジェクト {name} を作りましたが、雛形に誤りがあります（{len(diags)} 件）')
    return
  endif
  util.Info($'Onsa のプロジェクト {name} を作りました（{dir}）')
enddef

# 名前の検査（[package] の name の規則）。問題が無ければ ''。
export def CheckName(name: string): string
  if name !~ '^[a-z]'
    return $'"{name}" は英小文字で始めます（例: {Suggest(name)}）'
  endif
  if name !~ '^[a-z][a-z0-9_]*$'
    return $'"{name}" には英小文字・数字・_ だけを使います（例: {Suggest(name)}）'
  endif
  if name =~ '__'
    return $'"{name}" に __ は使えません（例: {Suggest(name)}）'
  endif
  if name == 'std'
    return '"std" は標準ライブラリの名前です'
  endif
  return ''
enddef

# 規則に合わせた名前の例
export def Suggest(name: string): string
  var s = name
    ->substitute('\(\l\)\(\u\)', '\1_\2', 'g')
    ->tolower()
    ->substitute('[^a-z0-9_]', '_', 'g')
    ->substitute('__\+', '_', 'g')
    ->substitute('^[_0-9]\+', '', '')
  if s == '' || s == 'std'
    s = 'my_project'
  endif
  return s
enddef

# 作るファイル（g:onsa_init_template_dir があればその中身）
export def Files(name: string): dict<list<string>>
  const tdir = get(g:, 'onsa_init_template_dir', '')
  if tdir != ''
    return FromTemplate(expand(tdir), name)
  endif
  return {
    'onsa.toml': [
      '[package]',
      $'name = "{name}"',
      'edition = "2026"',
    ],
    'main.onsa': [
      $'//! {name} のエントリ。',
      '',
      '/// 二つの値を足す。',
      'pub fn add(a: I32, b: I32) -> I32 {',
      '  a + b',
      '}',
      '',
      '/// `:Onsa run` で実行する入口（仕様 §8.5）。',
      'pub fn main() {',
      '  let _ = add(1, 2)',
      '}',
      '',
      'test "add" {',
      '  assert add(1, 2) == 3',
      '}',
    ],
    '.gitignore': ['/target/'],
  }
enddef

def FromTemplate(tdir: string, name: string): dict<list<string>>
  if !isdirectory(tdir)
    throw $'onsa: g:onsa_init_template_dir のディレクトリがありません: {tdir}'
  endif
  var out: dict<list<string>> = {}
  for path in globpath(tdir, '**', true, true) + globpath(tdir, '**/.*', true, true)
    if isdirectory(path) || fnamemodify(path, ':t') =~ '^\.\.\?$'
      continue
    endif
    const rel = substitute(util.Rel(path, tdir), '{{name}}', name, 'g')
    out[rel] = readfile(path)->map((_, l) => substitute(l, '{{name}}', name, 'g'))
  endfor
  return out
enddef
