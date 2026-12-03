vim9script
# 共通の処理（SPEC.md §4.3）: メッセージ、設定の読み取り、onsa の解決、パッケージの特定、
# 未保存のバッファの保存、パッケージのファイルの列挙、マニフェストの読み取り。
#
# 利用者に見せる誤りは 'onsa: ' で始まる例外として投げ、:Onsa の入口（autoload/onsa.vim）と
# ジョブのコールバック（autoload/onsa/job.vim）が捕まえてメッセージにする。

# プラグインのリポジトリのルート（templates/ と primer/ を探すため）
export const plugin_root = expand('<sfile>:p:h:h:h')

# 最後に使ったパッケージ（プラグインのバッファから :Onsa を使ったときの既定）
var last_pkg: dict<any> = {}

# ---------------------------------------------------------------------------
# メッセージ

export def Error(msg: string)
  echohl ErrorMsg
  echomsg msg =~ '^onsa' ? msg : 'onsa: ' .. msg
  echohl None
enddef

export def Warn(msg: string)
  echohl WarningMsg
  echomsg msg =~ '^onsa' ? msg : 'onsa: ' .. msg
  echohl None
enddef

export def Info(msg: string)
  echomsg msg =~ '^onsa' ? msg : 'onsa: ' .. msg
enddef

# 'onsa: ' で始まる例外の文面から、利用者に見せる文を取り出す
export def ExceptionMessage(e: string): string
  return substitute(e, '^onsa:\s*', '', '')
enddef

# ---------------------------------------------------------------------------
# 設定（b: が g: より先）

export def Get(name: string, default: any): any
  if has_key(b:, name)
    return b:[name]
  endif
  return get(g:, name, default)
enddef

# ---------------------------------------------------------------------------
# onsa の解決（§4.3.1）

var version_checked = false

export def OnsaCommand(): list<string>
  const c = get(g:, 'onsa_command', '')
  var cmd: list<string>
  if type(c) == v:t_list
    cmd = copy(c)
  elseif type(c) == v:t_string && c != ''
    cmd = [c]
  else
    cmd = ['onsa']
  endif
  if empty(cmd)
    throw 'onsa: g:onsa_command が空です'
  endif
  cmd[0] = expand(cmd[0])
  if !executable(cmd[0])
    throw $'onsa: onsa のコマンドが見つかりません（{cmd[0]}）。g:onsa_command に経路を設定してください'
  endif
  if !version_checked
    version_checked = true
    const v = systemlist(join(map(copy(cmd), (_, a) => shellescape(a))) .. ' --version')
    g:onsa_version = v:shell_error == 0 ? join(v, ' / ') : ''
  endif
  return cmd
enddef

# onsa のあるディレクトリ（g:onsa_command が経路で指定されているとき）。無ければ ''。
export def OnsaDir(): string
  const c = get(g:, 'onsa_command', '')
  const first = type(c) == v:t_list ? (empty(c) ? '' : c[0]) : c
  if type(first) != v:t_string || first !~ '/'
    return ''
  endif
  return fnamemodify(expand(first), ':p:h')
enddef

# ---------------------------------------------------------------------------
# 経路

# 絶対の経路にそろえる（末尾の / を外す）
export def Abs(path: string): string
  var p = fnamemodify(expand(path), ':p')
  if p =~ '/$' && p != '/'
    p = p[: -2]
  endif
  return p
enddef

# path が dir の下（dir そのものを含む）にあるか
export def IsUnder(path: string, dir: string): bool
  const p = Abs(path)
  const d = Abs(dir)
  return p == d || stridx(p, d .. '/') == 0
enddef

# root からの相対の経路（区切りは /）
export def Rel(path: string, root: string): string
  const p = Abs(path)
  const r = Abs(root)
  if stridx(p, r .. '/') == 0
    return p[len(r) + 1 :]
  endif
  return p
enddef

# 経路のファイルを読み込んだバッファの番号（無ければ -1）。正規表現でなく経路で比べ、
# シンボリックリンク（macOS の /var と /private/var など）も解いて比べる。
export def BufNr(path: string): number
  const want = resolve(Abs(path))
  for info in getbufinfo()
    if info.name != '' && (info.name == path || resolve(info.name) == want)
      return info.bufnr
    endif
  endfor
  return -1
enddef

# ---------------------------------------------------------------------------
# パッケージの特定（§4.3.2）

# 起点の経路: 今のバッファが .onsa か onsa.toml ならそのファイル、プラグインのバッファなら
# 最後に使ったパッケージ、それ以外は作業ディレクトリ。
def ContextPath(): string
  const name = expand('%:p')
  if &buftype == '' && name != '' && (name =~ '\.onsa$' || fnamemodify(name, ':t') == 'onsa.toml')
    return name
  endif
  if get(b:, 'onsa_plugin_buffer', false) && !empty(last_pkg)
    return last_pkg.root
  endif
  return getcwd()
enddef

# 上へ onsa.toml を探す。見つからなければ ''。
def FindManifest(dir: string): string
  var d = Abs(dir)
  while true
    if filereadable(d .. '/onsa.toml')
      return d .. '/onsa.toml'
    endif
    const parent = fnamemodify(d, ':h')
    if parent == d
      return ''
    endif
    d = parent
  endwhile
  return ''
enddef

# パッケージを特定する。結果は {root, manifest, single, file, name}。
#   single: onsa.toml の無い単一ファイルのパッケージ（file はそのファイル）
export def FindPackage(start: string = ''): dict<any>
  const from = Abs(start == '' ? ContextPath() : start)
  const dir = isdirectory(from) ? from : fnamemodify(from, ':h')
  var manifest = FindManifest(dir)
  if manifest == ''
    manifest = FindManifest(resolve(dir))
  endif
  var pkg: dict<any>
  if manifest != ''
    const root = fnamemodify(manifest, ':h')
    pkg = {root: root, manifest: manifest, single: false, file: '', name: ReadManifest(manifest).name}
  elseif from =~ '\.onsa$' && filereadable(from)
    pkg = {root: dir, manifest: '', single: true, file: from, name: fnamemodify(from, ':t:r')}
  else
    throw 'onsa: Onsa のパッケージが見つかりません（onsa.toml も .onsa のファイルもありません）'
  endif
  last_pkg = pkg
  return pkg
enddef

export def LastPackage(): dict<any>
  return last_pkg
enddef

# onsa に渡す <経路>: パッケージ全体ならルート、単一ファイルならそのファイル
export def PathArg(pkg: dict<any>): string
  return pkg.single ? pkg.file : pkg.root
enddef

# 今のバッファの .onsa ファイル（パッケージの中のもの）。無ければ例外。
export def CurrentOnsaFile(pkg: dict<any>): string
  const name = expand('%:p')
  if &buftype != '' || name !~ '\.onsa$'
    throw 'onsa: 今のバッファは .onsa のファイルではありません'
  endif
  if !IsUnder(name, pkg.root)
    throw 'onsa: 今のファイルはパッケージの外にあります'
  endif
  return Abs(name)
enddef

# ファイルのモジュールの経路（dsp/gain.onsa → dsp.gain）
export def ModulePath(file: string, pkg: dict<any>): string
  const rel = pkg.single ? fnamemodify(file, ':t') : Rel(file, pkg.root)
  return substitute(fnamemodify(rel, ':r'), '/', '.', 'g')
enddef

# ---------------------------------------------------------------------------
# バッファの保存（§4.3.3）

# バッファを表示しているウィンドウで cmd を実行する。表示していなければ、隠したポップアップの中で。
export def ExecuteIn(bufnr: number, cmd: string)
  const wins = win_findbuf(bufnr)
  if !empty(wins)
    win_execute(wins[0], cmd)
    return
  endif
  const id = popup_create(bufnr, {hidden: true})
  try
    win_execute(id, cmd)
  finally
    popup_close(id)
  endtry
enddef

# ウィンドウを閉じる（最後の一つなら閉じない）。win_execute(w, 'close') は使わない:
# その中は execute() の中と同じ扱いで、閉じたときに走る BufEnter などの自動コマンドが
# :redir を使うと E930 になる（neosnippet など）。
export def CloseWindow(w: number)
  if winnr('$') == 1 && tabpagenr('$') == 1
    return
  endif
  const nr = win_id2win(w)
  if nr > 0
    execute $':{nr}close'
    return
  endif
  # 他のタブのウィンドウ
  const cur = win_getid()
  if win_gotoid(w)
    close
    win_gotoid(cur)
  endif
enddef

# 表示していないバッファも保存する
export def WriteBuffer(bufnr: number)
  ExecuteIn(bufnr, 'silent update')
enddef

def IsPackageFile(name: string, pkg: dict<any>): bool
  if pkg.single
    return Abs(name) == pkg.file
  endif
  return IsUnder(name, pkg.root) && (name =~ '\.onsa$' || fnamemodify(name, ':t') == 'onsa.toml')
enddef

# パッケージの変更済みのバッファを保存する。g:onsa_autowrite が 0 なら、あれば例外。
export def Autowrite(pkg: dict<any>)
  var modified: list<dict<any>> = []
  for info in getbufinfo({bufmodified: 1})
    if info.name != '' && getbufvar(info.bufnr, '&buftype') == '' && IsPackageFile(info.name, pkg)
      modified->add(info)
    endif
  endfor
  if empty(modified)
    return
  endif
  if !Get('onsa_autowrite', 1)
    const names = modified->mapnew((_, i) => Rel(i.name, pkg.root))
    throw 'onsa: 保存していないファイルがあります: ' .. join(names, ', ')
  endif
  for info in modified
    WriteBuffer(info.bufnr)
  endfor
enddef

# ---------------------------------------------------------------------------
# パッケージのファイルの列挙（§4.3.8）

# ルートからの相対の経路（区切り /）を返す
export def CollectFiles(pkg: dict<any>): list<string>
  if pkg.single
    return [fnamemodify(pkg.file, ':t')]
  endif
  var out: list<string> = []
  Walk(pkg.root, '', out)
  return sort(out)
enddef

def Walk(dir: string, rel: string, out: list<string>)
  var entries: list<dict<any>>
  try
    entries = readdirex(dir)
  catch
    throw $'onsa: ディレクトリを読めません: {dir}'
  endtry
  for e in entries
    const name: string = e.name
    if name =~ '^\.'
      continue
    endif
    if rel == '' && (name == 'tests' || name == 'target')
      continue
    endif
    const path = dir .. '/' .. name
    const relpath = rel == '' ? name : rel .. '/' .. name
    if e.type == 'dir'
      if filereadable(path .. '/onsa.toml')
        continue
      endif
      Walk(path, relpath, out)
    elseif e.type == 'file' && name =~ '\.onsa$'
      out->add(relpath)
    endif
  endfor
enddef

# ---------------------------------------------------------------------------
# マニフェストの読み取り（簡易。§4.3.8）
# 結果は {name, export_prefix, has_export, targets: {名前: {kind}}}

export def ReadManifest(path: string): dict<any>
  var r: dict<any> = {name: '', export_prefix: '', has_export: false, targets: {}}
  if !filereadable(path)
    return r
  endif
  var table = ''
  for raw in readfile(path)
    const line = substitute(raw, '^\s\+', '', '')
    if line == '' || line =~ '^#'
      continue
    endif
    var m = matchlist(line, '^\[\s*\([^]]\{-}\)\s*\]')
    if !empty(m) && line !~ '^\[\['
      table = m[1]
      if table == 'export'
        r.has_export = true
      endif
      const t = matchlist(table, '^targets\.\(\h\w*\)$')
      if !empty(t) && !has_key(r.targets, t[1])
        r.targets[t[1]] = {kind: ''}
      endif
      continue
    endif
    if line =~ '^\[\['
      table = ''
      continue
    endif
    m = matchlist(line, '^\([A-Za-z0-9_-]\+\)\s*=\s*"\([^"]*\)"')
    if empty(m)
      continue
    endif
    const [key, value] = [m[1], m[2]]
    if table == 'package' && key == 'name'
      r.name = value
    elseif table == 'export' && key == 'prefix'
      r.export_prefix = value
    else
      const t = matchlist(table, '^targets\.\(\h\w*\)$')
      if !empty(t) && key == 'kind'
        r.targets[t[1]].kind = value
      endif
    endif
  endfor
  return r
enddef

# ---------------------------------------------------------------------------
# 一時ディレクトリへの写し（run と render が使う。§7.4.2 の 5）

# パッケージを dest に写し、写したモジュールのファイル（相対の経路）を返す。
# 単一ファイルのパッケージには最小のマニフェストを置く。
export def CopyPackage(pkg: dict<any>, dest: string): list<string>
  mkdir(dest, 'p')
  const files = CollectFiles(pkg)
  if pkg.single
    writefile(readfile(pkg.file, 'b'), dest .. '/' .. files[0], 'b')
    writefile(['[package]', 'name = "onsa_vim_run_pkg"', 'edition = "2026"'], dest .. '/onsa.toml')
    return files
  endif
  writefile(readfile(pkg.manifest, 'b'), dest .. '/onsa.toml', 'b')
  for rel in files
    const to = dest .. '/' .. rel
    mkdir(fnamemodify(to, ':h'), 'p')
    writefile(readfile(pkg.root .. '/' .. rel, 'b'), to, 'b')
  endfor
  return files
enddef

# files（相対の経路）と重ならないモジュールの名前を作る（base、base_2、base_3 …）
export def UniqueModule(files: list<string>, base: string): string
  var name = base
  var n = 1
  while index(files, name .. '.onsa') >= 0
    n += 1
    name = $'{base}_{n}'
  endwhile
  return name
enddef

# ---------------------------------------------------------------------------
# 出力バッファ（§4.3.7）

# プラグインのバッファ（onsa://output など）を探す。名前は経路に展開されることがあるので、
# 作るときに付けたバッファ変数 b:onsa_buffer_name で探す。無ければ -1。
export def FindPluginBuffer(name: string): number
  for info in getbufinfo()
    if getbufvar(info.bufnr, 'onsa_buffer_name', '') == name
      return info.bufnr
    endif
  endfor
  return -1
enddef

# プラグインのバッファを探し、無ければ作る（buftype=nofile、一覧に出さない）
export def PluginBuffer(name: string): number
  var b = FindPluginBuffer(name)
  if b > 0
    return b
  endif
  b = bufadd(name)
  bufload(b)
  setbufvar(b, '&buftype', 'nofile')
  setbufvar(b, '&bufhidden', 'hide')
  setbufvar(b, '&swapfile', 0)
  setbufvar(b, '&buflisted', 0)
  setbufvar(b, 'onsa_plugin_buffer', true)
  setbufvar(b, 'onsa_buffer_name', name)
  return b
enddef

# name のバッファ（onsa://output など）を下に開き（再利用）、lines を書く。
# 開いたウィンドウの番号を返す。前のウィンドウには戻る。
export def ShowOutput(name: string, lines: list<string>, height: number = 12): number
  const prev = win_getid()
  const bufnr = PluginBuffer(name)
  var wins = win_findbuf(bufnr)
  var winid: number
  if empty(wins)
    botright split
    execute $'resize {height}'
    execute $'buffer {bufnr}'
    winid = win_getid()
    nnoremap <buffer> <silent> q <Cmd>close<CR>
  else
    winid = wins[0]
  endif
  setbufvar(bufnr, '&modifiable', 1)
  deletebufline(bufnr, 1, '$')
  setbufline(bufnr, 1, lines)
  setbufvar(bufnr, '&modifiable', 0)
  setbufvar(bufnr, '&modified', 0)
  win_gotoid(prev)
  return winid
enddef

# ---------------------------------------------------------------------------
# includeexpr（§5.2）: use の経路をファイルに写す

export def IncludeExpr(fname: string = ''): string
  const given = fname == '' ? v:fname : fname
  var name = substitute(given, '[.{,]\+$', '', '')
  var parts = split(name, '\.')
  if empty(parts)
    return given
  endif
  var base: string
  if parts[0] == 'std'
    const std = get(g:, 'onsa_std_dir', '')
    if std == ''
      return given
    endif
    base = expand(std)
    parts = parts[1 :]
  else
    try
      base = FindPackage(expand('%:p')).root
    catch
      return given
    endtry
  endif
  # 長い方から試す（最後の要素は項目の名前のことがある）
  while !empty(parts)
    const path = base .. '/' .. join(parts, '/') .. '.onsa'
    if filereadable(path)
      return path
    endif
    parts = parts[: -2]
  endwhile
  return given
enddef
