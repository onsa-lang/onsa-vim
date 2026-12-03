vim9script
# :Onsa render（SPEC.md §7.8）: flow の出力を WAV にして再生する。
#
# 一時コピーに、式を本体にしたラッパーの flow を @export 付きで足し、kind = "staticlib" で
# ビルドする。templates/render_host.c から作った C のホストとリンクして実行し、WAV を書く。
# 利用者のソースと onsa.toml は変えない。

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'
import autoload 'onsa/run.vim'

const target_name = 'onsa_vim_render'
const signals = ['noise', 'impulse', 'chirp']

var last_expr = ''
var last_out: dict<string> = {wet: '', dry: ''}
var play_queue: list<string> = []

# ---------------------------------------------------------------------------
# 入口

# :Onsa render [--in {入力}] [--ab] [--tail {秒}] [--seconds {秒}] [{式}]
# :Onsa render play [dry] / :Onsa render stop
export def Command(args: string)
  if args =~ '^\s*stop\s*$'
    StopPlay()
    util.Info('再生を止めました')
    return
  endif
  const pm = matchlist(args, '^\s*play\%(\s\+\(dry\)\)\=\s*$')
  if !empty(pm)
    const path = pm[1] == 'dry' ? last_out.dry : last_out.wet
    if path == '' || !filereadable(path)
      throw 'onsa: まだ鳴らせる WAV がありません（先に :Onsa render で作ってください）'
    endif
    Play([path])
    return
  endif
  var o = ParseArgs(args)
  const pkg = util.FindPackage()
  const file = util.CurrentOnsaFile(pkg)
  const module = util.ModulePath(file, pkg)
  const lines = getline(1, '$')
  if o.expr == ''
    o.expr = DefaultExpr(lines, line('.'), o.in != '')
  endif
  if o.expr == ''
    o.expr = trim(input('鳴らす式: ', last_expr))
    redraw
    if o.expr == ''
      throw 'onsa: 取りやめました'
    endif
  endif
  last_expr = o.expr
  o.has_input = UsesName(o.expr, 'input')
  o.has_sweep = UsesName(o.expr, 'sweep')
  if o.has_input && o.in == ''
    throw 'onsa: 式が input を使っています。--in で入力を指定してください（noise、impulse、chirp、sine:440、音声ファイル）'
  endif
  if o.in != '' && !o.has_input
    util.Warn('式が input を使わないので、入力は無視されます')
  endif
  o.source = ResolveSource(o.in, pkg)
  o.names = ExprNames(o.expr, TopLevelNames(lines))
  util.Autowrite(pkg)
  run.CheckThen(pkg, () => {
    Start(pkg, module, o)
  })
enddef

# ---------------------------------------------------------------------------
# 引数と式

# 引数を {in, ab, tail, seconds, expr} にする。数を取らない値は -1。
export def ParseArgs(args: string): dict<any>
  var o: dict<any> = {in: '', ab: false, tail: -1.0, seconds: -1.0, expr: ''}
  var rest = args
  while true
    var m = matchlist(rest, '^\s*--in\s\+\(\S\+\)\(.*\)$')
    if !empty(m)
      o.in = m[1]
      rest = m[2]
      continue
    endif
    m = matchlist(rest, '^\s*--ab\%(\s\+\|$\)\(.*\)$')
    if !empty(m)
      o.ab = true
      rest = m[1]
      continue
    endif
    m = matchlist(rest, '^\s*--\(tail\|seconds\)\s\+\(\S\+\)\(.*\)$')
    if !empty(m)
      if m[2] !~ '^\d\+\%(\.\d\+\)\=$'
        throw $'onsa: --{m[1]} には秒数（0 以上の数）を書きます: {m[2]}'
      endif
      o[m[1]] = str2float(m[2])
      rest = m[3]
      continue
    endif
    m = matchlist(rest, '^\s*\(--\S*\)')
    if !empty(m)
      throw $'onsa: 知らない引数です: {m[1]}（--in、--ab、--tail、--seconds）'
    endif
    break
  endwhile
  o.expr = trim(rest)
  return o
enddef

# 式に、. の後ろでない名前 name があるか
export def UsesName(expr: string, name: string): bool
  return expr =~ '\%(\.\s*\)\@<!\<' .. name .. '\>'
enddef

# モジュールの最上位で宣言された flow・fn・const の名前
export def TopLevelNames(lines: list<string>): list<string>
  var out: list<string> = []
  for l in lines
    const m = matchlist(l, '^\%(pub\s\+\|priv\s\+\)\=\%(rt\s\+\)\=\%(flow\|fn\|const\)\s\+\(\h\w*\)')
    if !empty(m)
      out->add(m[1])
    endif
  endfor
  return uniq(sort(out))
enddef

# 式に現れる名前のうち、モジュールの最上位の名前（input・sweep を除く）
export def ExprNames(expr: string, top: list<string>): list<string>
  var found: list<string> = []
  var start = 0
  while true
    const [word, s, e] = matchstrpos(expr, '\%(\.\s*\)\@<!\<\h\w*\>', start)
    if s < 0
      break
    endif
    if index(top, word) >= 0 && word != 'input' && word != 'sweep'
      found->add(word)
    endif
    start = e
  endwhile
  return uniq(sort(found))
enddef

# 式を省いたとき（§7.8.2）: カーソルのある flow から式を作る。作れなければ ''。
export def DefaultExpr(lines: list<string>, lnum: number, has_in: bool): string
  var i = min([lnum, len(lines)]) - 1
  while i >= 0
    const m = matchlist(lines[i], '^\s*\%(pub\s\+\|priv\s\+\)\=flow\s\+\(\h\w*\)\s*(')
    if !empty(m)
      const params = FlowParams(lines, i)
      if !has_in && empty(params)
        return $'{m[1]}~()'
      endif
      if has_in && len(params) == 1 && params[0] =~ '\<at\s\+sample\>'
        return $'{m[1]}~(input)'
      endif
      return ''
    endif
    i -= 1
  endwhile
  return ''
enddef

# flow の見出し（i 行目から）の入力の並び
def FlowParams(lines: list<string>, i: number): list<string>
  var head = ''
  var j = i
  while j < len(lines) && j < i + 40
    head ..= lines[j] .. "\n"
    if lines[j] =~ '{\s*\%(//.*\)\=$'
      break
    endif
    j += 1
  endwhile
  head = head->substitute('//[^\n]*', '', 'g')->substitute('@\h\w*\%(([^)]*)\)\=', '', 'g')
  const m = matchlist(head, '(\(\_.\{-}\))\_s*->')
  if empty(m)
    return []
  endif
  return split(m[1], ',')->map((_, p) => trim(p))->filter((_, p) => p != '')
enddef

# 入力の指定を、ホストに渡す形と変換の要否にする
def ResolveSource(input: string, pkg: dict<any>): dict<string>
  if input == ''
    return {arg: 'none', file: ''}
  endif
  if index(signals, input) >= 0
    return {arg: input, file: ''}
  endif
  if input =~ '^sine:'
    if input !~ '^sine:\d\+\%(\.\d\+\)\=$'
      throw $'onsa: sine の周波数は数で書きます（sine:440）: {input}'
    endif
    return {arg: input, file: ''}
  endif
  const p = expand(input)
  for cand in [p, pkg.root .. '/' .. p, getcwd() .. '/' .. p]
    if p =~ '^/' && cand != p
      continue
    endif
    if filereadable(cand)
      return {arg: 'file', file: util.Abs(cand)}
    endif
  endfor
  throw $'onsa: 入力のファイルが見つかりません: {input}（noise、impulse、chirp、sine:440 か、音声ファイル）'
enddef

# ---------------------------------------------------------------------------
# 手順（§7.8.3）

def Start(pkg: dict<any>, module: string, o: dict<any>)
  const tmp = tempname() .. '_onsa_render'
  mkdir(tmp, 'p')
  var ctx: dict<any> = {pkg: pkg, module: module, o: o, tmp: tmp,
    rate: util.Get('onsa_render_rate', 48000),
    outdir: pkg.root .. '/target/onsa-vim'}
  if o.source.arg == 'file'
    const conv: list<string> = util.Get('onsa_render_converter',
      ['afconvert', '-f', 'WAVE', '-d', 'LEF32@{rate}', '{in}', '{out}'])
    const out = tmp .. '/input.wav'
    const cmd = conv->mapnew((_, a) => a->substitute('{rate}', string(ctx.rate), 'g')
      ->substitute('{in}', o.source.file, 'g')->substitute('{out}', out, 'g'))
    job.Start('render', cmd, tmp, Guarded(ctx, (res) => {
      if res.status != 0 || !filereadable(out)
        throw $'onsa: 入力のファイルを変換できません: ' .. (res.err != '' ? split(res.err, "\n")[0] : $'終了コード {res.status}')
      endif
      ctx.input_wav = out
      Build(ctx)
    }), {label: 'render: 変換'})
  else
    Build(ctx)
  endif
enddef

# 失敗したら一時ディレクトリを消してから例外を上げる
def Guarded(ctx: dict<any>, F: func(dict<any>)): func(dict<any>)
  return (res) => {
    try
      F(res)
    catch
      delete(ctx.tmp, 'rf')
      throw v:exception
    endtry
  }
enddef

# ラッパー（§7.8.3 の 6）
export def Wrapper(module: string, names: list<string>, expr: string, has_input: bool, has_sweep: bool): list<string>
  var lines: list<string> = []
  if len(names) == 1
    lines->add($'use {module}.{names[0]}')
  elseif len(names) > 1
    lines->add($'use {module}.{{{join(names, ", ")}}}')
  endif
  if !empty(lines)
    lines->add('')
  endif
  lines->add('@export')
  if !has_input && !has_sweep
    lines->add('pub flow preview() -> F32 at sample {')
  else
    lines->add('pub flow preview(')
    if has_input
      lines->add('  input: F32 at sample,')
    endif
    if has_sweep
      lines += ['  @param(min: 0.0, max: 1.0, default: 0.0)', '  sweep: F32 at block,']
    endif
    lines->add(') -> F32 at sample {')
  endif
  lines += ['  ' .. expr, '}']
  return lines
enddef

def Build(ctx: dict<any>)
  const pkg = ctx.pkg
  const o = ctx.o
  const pkgdir = ctx.tmp .. '/pkg'
  const files = util.CopyPackage(pkg, pkgdir)
  const wrapper = util.UniqueModule(files, 'onsa_vim_render')
  ctx.wrapper_file = wrapper .. '.onsa'
  # マニフェストに足す（§7.8.3 の 5）
  const manifest = util.ReadManifest(pkgdir .. '/onsa.toml')
  var extra = ['']
  if !manifest.has_export
    extra += ['[export]', 'prefix = "ov_"', '']
  endif
  extra += [$'[targets.{target_name}]', 'kind = "staticlib"', 'platform = "host"']
  writefile(extra, pkgdir .. '/onsa.toml', 'a')
  writefile(Wrapper(ctx.module, o.names, o.expr, o.has_input, o.has_sweep), pkgdir .. '/' .. ctx.wrapper_file)
  ctx.pkgdir = pkgdir
  job.Onsa('render', ['build', '--target', target_name, pkgdir], pkgdir, Guarded(ctx, (res) => {
    if res.status == 0
      Compile(ctx)
      return
    endif
    BuildFailed(ctx, res)
  }), {label: 'render: ビルド'})
enddef

def BuildFailed(ctx: dict<any>, res: dict<any>)
  if res.status == 101
    util.ShowOutput('onsa://output', ['onsa の内部エラー（コンパイラの不具合）', ''] + split(res.err, "\n"))
    throw 'onsa: onsa render: onsa の内部エラーです（コンパイラの不具合）'
  endif
  var diags = diag.ParseText(res.out .. "\n" .. res.err, ctx.pkgdir)
  if empty(diags)
    util.ShowOutput('onsa://output', split(res.out, "\n") + split(res.err, "\n"))
    throw $'onsa: onsa render: ビルドに失敗しました（終了コード {res.status}）。onsa://output を見てください'
  endif
  const wfile = ctx.pkgdir .. '/' .. ctx.wrapper_file
  const in_wrapper = copy(diags)->filter((_, d) => d.span.file == wfile)
  # 元のファイルを指すように直す
  var in_source: list<dict<any>> = []
  for d in diags
    if d.span.file != wfile
      var c = deepcopy(d)
      c.span.file = ctx.pkg.root .. '/' .. util.Rel(d.span.file, ctx.pkgdir)
      in_source->add(c)
    endif
  endfor
  util.ShowOutput('onsa://output', ['onsa render: ビルドの診断', ''] + split(res.out, "\n") + split(res.err, "\n"))
  if !empty(in_source)
    diag.SetQf('Onsa render', diag.ToQfItems(ctx.pkg.root, in_source))
  endif
  if !empty(in_wrapper)
    throw $'onsa: 式の誤り: [{in_wrapper[0].code}] {in_wrapper[0].message}'
  endif
  throw $'onsa: onsa render: ビルドで {len(in_source)} 件の誤りが出ました（quickfix を見てください）'
enddef

# ホストを作ってコンパイルする（§7.8.3 の 8、9）
def Compile(ctx: dict<any>)
  const outdir = ctx.pkgdir .. '/target/' .. target_name
  var build = json_decode(join(readfile(outdir .. '/onsa_build.json'), "\n"))
  const headers = copy(build.files)->filter((_, f) => f =~ '\.h$' && f !~ '^onsa')
  if empty(headers)
    throw 'onsa: onsa render: 生成されたヘッダが見つかりません'
  endif
  const names = HeaderNames(readfile(outdir .. '/' .. headers[0]))
  const host_c = ctx.tmp .. '/host.c'
  writefile(HostSource(headers[0], names.fn, names.macro), host_c)
  const lib = substitute(substitute(build.archive, '^lib', '', ''), '\.a$', '', '')
  const host = ctx.tmp .. '/host'
  const cc: list<string> = util.Get('onsa_cc', ['cc'])
  const cmd = copy(cc) + build.cflags + [
    $'-DONSA_VIM_HAS_INPUT={ctx.o.has_input ? 1 : 0}',
    $'-DONSA_VIM_HAS_SWEEP={ctx.o.has_sweep ? 1 : 0}',
    host_c, '-I' .. outdir, '-L' .. outdir, '-l' .. lib, '-lm', '-o', host]
  ctx.host = host
  job.Start('render', cmd, ctx.tmp, Guarded(ctx, (res) => {
    if res.status != 0
      util.ShowOutput('onsa://output', ['onsa render: C のホストのコンパイルに失敗しました', ''] + split(res.out, "\n") + split(res.err, "\n"))
      throw 'onsa: onsa render: C のホストをコンパイルできません。onsa://output を見てください'
    endif
    Exec(ctx)
  }), {label: 'render: コンパイル'})
enddef

# 生成されたヘッダから、関数とマクロの頭の名前を読む
export def HeaderNames(lines: list<string>): dict<string>
  var fn = ''
  var macro = ''
  for l in lines
    var m = matchlist(l, '^\s*int\s\+\(\h\w*\)_init\s*(')
    if !empty(m) && fn == ''
      fn = m[1]
    endif
    m = matchlist(l, '^\s*#\s*define\s\+\(\h\w*\)_ALIGN\>')
    if !empty(m) && macro == ''
      macro = m[1]
    endif
  endfor
  if fn == '' || macro == ''
    throw 'onsa: onsa render: 生成されたヘッダから名前を読めません'
  endif
  return {fn: fn, macro: macro}
enddef

export def HostSource(header: string, fn: string, macro: string): list<string>
  const tpl = util.plugin_root .. '/templates/render_host.c'
  if !filereadable(tpl)
    throw $'onsa: ひな形がありません: {tpl}'
  endif
  return readfile(tpl)->map((_, l) => l->substitute('@@HEADER@@', header, 'g')
    ->substitute('@@FN@@', fn, 'g')->substitute('@@MACRO@@', macro, 'g'))
enddef

# ホストを実行して WAV を書く（§7.8.3 の 10〜13）
def Exec(ctx: dict<any>)
  const o = ctx.o
  mkdir(ctx.outdir, 'p')
  const wet = ctx.outdir .. '/render.wav'
  const dry = ctx.outdir .. '/render_dry.wav'
  delete(dry)
  const seconds = o.seconds >= 0 ? o.seconds : util.Get('onsa_render_seconds', 2.0)
  const tail = o.tail >= 0 ? o.tail : util.Get('onsa_render_tail', 0.5)
  const max = util.Get('onsa_render_max_seconds', 60)
  const source = o.source.arg == 'file' ? 'file:' .. ctx.input_wav : o.source.arg
  const cmd = [ctx.host, wet, o.source.arg == 'none' ? '-' : dry, string(ctx.rate),
    string(seconds), string(tail), string(max), source]
  job.Start('render', cmd, ctx.tmp, Guarded(ctx, (res) => {
    delete(ctx.tmp, 'rf')
    if res.status != 0
      throw 'onsa: onsa render: ' .. (res.err != '' ? join(split(res.err, "\n"), ' / ') : $'失敗しました（終了コード {res.status}）')
    endif
    const r = ParseResult(res.out)
    last_out = {wet: wet, dry: filereadable(dry) ? dry : ''}
    Report(ctx, r, wet)
    if util.Get('onsa_render_play', 1)
      if o.ab || util.Get('onsa_render_ab', 0)
        if last_out.dry == ''
          util.Info('入力が無いので、処理後の音だけを鳴らします')
          Play([wet])
        else
          Play([last_out.dry, wet])
        endif
      else
        Play([wet])
      endif
    endif
  }), {label: 'render: 実行'})
enddef

export def ParseResult(out: string): dict<any>
  var r: dict<any> = {}
  for kv in split(trim(out))
    const m = matchlist(kv, '^\(\w\+\)=\(.*\)$')
    if !empty(m)
      r[m[1]] = m[1] == 'peak' ? str2float(m[2]) : str2nr(m[2])
    endif
  endfor
  return r
enddef

def Report(ctx: dict<any>, r: dict<any>, wet: string)
  const rate = get(r, 'rate', ctx.rate)
  const secs = rate > 0 ? 1.0 * get(r, 'frames', 0) / rate : 0.0
  const peak: float = get(r, 'peak', 0.0)
  const db = peak > 0.0 ? printf('%.1f dBFS', 20.0 * log10(peak)) : '-inf dBFS'
  const src = ctx.o.in == '' ? 'flow' : ctx.o.in
  var msg = $'onsa render: {src} → {util.Rel(wet, ctx.pkg.root)}（{printf("%.1f", secs)} 秒、{get(r, "ch", 1)} ch、ピーク {db}、クリップ {get(r, "clipped", 0)}）'
  if get(r, 'truncated', 0)
    msg ..= $' 入力が長いので {util.Get("onsa_render_max_seconds", 60)} 秒で切りました'
  endif
  if get(r, 'clipped', 0) > 0 || get(r, 'nan', 0) > 0
    util.Warn(msg .. (get(r, 'nan', 0) > 0 ? $' NaN {r.nan} 個を 0 にしました' : ''))
  else
    util.Info(msg)
  endif
enddef

# ---------------------------------------------------------------------------
# 再生（§7.8.5）

def Play(paths: list<string>)
  StopPlay()
  play_queue = copy(paths)
  PlayNext()
enddef

def PlayNext()
  if empty(play_queue)
    return
  endif
  const path = remove(play_queue, 0)
  const player: list<string> = util.Get('onsa_render_player', ['afplay'])
  if !executable(player[0])
    throw $'onsa: 再生のコマンドがありません: {player[0]}（g:onsa_render_player）'
  endif
  job.Start('play', player + [path], '', (res) => {
    if res.status == 0
      PlayNext()
    endif
  }, {label: '再生', quiet: true})
enddef

export def StopPlay()
  play_queue = []
  job.Stop('play')
enddef

export def LastOutput(): dict<string>
  return last_out
enddef

# ---------------------------------------------------------------------------
# 補完

export def Complete(words: list<string>, lead: string): list<string>
  const prev = len(words) >= 2 ? words[-2] : ''
  if prev == '--in'
    return (signals + ['sine:440'])->filter((_, c) => stridx(c, lead) == 0)
      + getcompletion(lead, 'file')
  endif
  if prev == '--tail' || prev == '--seconds'
    return []
  endif
  var cands = ['--in', '--ab', '--tail', '--seconds']
  if len(words) == 2
    cands = ['play', 'stop'] + cands
  endif
  if &filetype == 'onsa'
    for l in getline(1, '$')
      const m = matchlist(l, '^\s*\%(pub\s\+\|priv\s\+\)\=flow\s\+\(\h\w*\)')
      if !empty(m)
        cands->add(m[1] .. '~(')
      endif
    endfor
  endif
  return cands->filter((_, c) => stridx(c, lead) == 0)
enddef
