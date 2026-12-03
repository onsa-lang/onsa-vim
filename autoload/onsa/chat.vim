vim9script
# AI チャット（SPEC.md §8、§9）: 端末でエージェントの CLI を動かし、横の入力欄から指示を送る。

import autoload 'onsa/util.vim'
import autoload 'onsa/job.vim'
import autoload 'onsa/diag.vim'
import autoload 'onsa/check.vim'
import autoload 'onsa/chatlog.vim'

const prompt_name = 'onsa-chat://prompt'

var term_buf = -1
var root = ''
var history: list<string> = []
var timer = -1
var mtimes: dict<number> = {}

const default_agents = {
  claude: {
    cmd: ['claude'],
    primer_args: ['--append-system-prompt', '{primer}'],
    spec_dir_args: ['--add-dir', '{dir}'],
    paste: 'bracketed',
    file_ref: '@{path}',
    # セッションの ID を決めて起動し、その記録を履歴のバッファに出す（§8.8）
    session_args: ['--session-id', '{id}'],
    history: true,
  },
}

# :Onsa chat [open|send|add|diag|history|log|close|restart]
export def Command(args: string, line1: number, line2: number, range: number)
  const sub = trim(args)
  if sub == '' || sub == 'open'
    Open()
  elseif sub == 'send'
    Send()
  elseif sub == 'add'
    Add(line1, line2, range)
  elseif sub == 'diag'
    AddDiag()
  elseif sub == 'history'
    ShowHistory()
  elseif sub == 'log'
    Log()
  elseif sub == 'close'
    Close()
  elseif sub == 'restart'
    Restart()
  else
    throw 'onsa: 使い方: :Onsa chat [open|send|add|diag|history|log|close|restart]'
  endif
enddef

# ---------------------------------------------------------------------------
# エージェントの設定（§8.6）

def Agent(): dict<any>
  const name = util.Get('onsa_chat_agent', 'claude')
  const agents = extend(copy(default_agents), get(g:, 'onsa_chat_agents', {}))
  if !has_key(agents, name)
    throw $'onsa: エージェント {name} の定義がありません（g:onsa_chat_agents）'
  endif
  return extend({name: name, paste: 'bracketed', file_ref: '`{path}`', primer_args: [], spec_dir_args: [], session_args: [], history: false}, agents[name])
enddef

# 要約版の本文（§9.3、§9.4）
export def PrimerText(): string
  const cmd = get(g:, 'onsa_primer_command', [])
  if !empty(cmd)
    const out = system(join(mapnew(cmd, (_, a) => shellescape(expand(a)))))
    if v:shell_error != 0
      throw $'onsa: g:onsa_primer_command が失敗しました（終了コード {v:shell_error}）'
    endif
    return out
  endif
  const file = expand(get(g:, 'onsa_primer_file', util.plugin_root .. '/primer/onsa-primer.md'))
  if !filereadable(file)
    util.Warn($'要約版がありません（{file}）。Onsa の説明なしでエージェントを起動します')
    return ''
  endif
  return join(readfile(file), "\n")
enddef

# id: セッションの ID（'' なら session_args を付けない）
export def AgentCommand(id: string = ''): list<string>
  const agent = Agent()
  var cmd: list<string> = copy(agent.cmd)
  if empty(cmd) || !executable(expand(cmd[0]))
    throw $'onsa: エージェントのコマンドが見つかりません: {get(cmd, 0, "")}'
  endif
  cmd[0] = expand(cmd[0])
  if id != ''
    cmd += agent.session_args->mapnew((_, a) => substitute(a, '{id}', id, 'g'))
  endif
  if !empty(agent.primer_args)
    const text = PrimerText()
    if text != ''
      cmd += agent.primer_args->mapnew((_, a) => a == '{primer}' ? text : a)
    endif
  endif
  const spec = get(g:, 'onsa_spec_dir', '')
  if spec != '' && !empty(agent.spec_dir_args)
    cmd += agent.spec_dir_args->mapnew((_, a) => substitute(a, '{dir}', expand(spec), 'g'))
  endif
  return cmd
enddef

# ---------------------------------------------------------------------------
# 画面（§8.2）

def TermRunning(): bool
  return term_buf > 0 && bufexists(term_buf) && term_getstatus(term_buf) =~ 'running'
enddef

def PromptBuf(): number
  const existed = util.FindPluginBuffer(prompt_name) > 0
  const b = util.PluginBuffer(prompt_name)
  if !existed
    if index(get(g:, 'markdown_fenced_languages', []), 'onsa') < 0
      g:markdown_fenced_languages = get(g:, 'markdown_fenced_languages', []) + ['onsa']
    endif
  endif
  return b
enddef

export def Open()
  var pkgroot = getcwd()
  try
    pkgroot = util.FindPackage().root
  catch /^onsa:/
  endtry
  if !TermRunning()
    StartTerm(pkgroot)
  elseif empty(win_findbuf(term_buf))
    ShowTerm()
  endif
  ShowPrompt()
enddef

def StartTerm(pkgroot: string)
  const agent = Agent()
  const id = agent.history && !empty(agent.session_args) ? NewSessionId() : ''
  const cmd = AgentCommand(id)
  root = pkgroot
  if id != ''
    chatlog.Start(id)
    chatlog.SetRoot(root)
  endif
  PlaceWindows()
  var env: dict<string> = {}
  const dir = util.OnsaDir()
  if dir != ''
    env.PATH = dir .. ':' .. $PATH
  endif
  # term_kill: :Onsa chat close はエージェントを動かしたまま閉じるので、Vim を終えるときに止める
  # （無いと、:qa が E947 で断られる）。
  # term_finish は既定のまま: 'open' だと、終了時に止めたエージェントの端末が開き、:q で終われない。
  # exit_cb でタイマーを止めない: 起動し直したとき、古い端末の終了が新しい端末のタイマーを止めてしまう。
  # タイマーは、端末が動いていなければ Poll() で自分で止まる。
  term_buf = term_start(cmd, {curwin: true, cwd: root, env: env,
    term_name: 'onsa-chat://agent', norestore: true, term_kill: 'term'})
  if term_buf <= 0
    throw 'onsa: エージェントの端末を開けません'
  endif
  setbufvar(term_buf, '&bufhidden', 'hide')
  setbufvar(term_buf, 'onsa_plugin_buffer', true)
  StartTimer()
enddef

# 端末用のウィンドウと（見えていなければ）入力欄を開き、端末用のウィンドウに移る。
# 入力欄の分割を端末より先に作るのは、起動の直後や表示の直後に端末の大きさが変わると、
# エージェントが画面を描き直して表示が乱れ、端末の履歴に同じ内容が重なって残るため。
def PlaceWindows()
  ShowTermWindow()
  if empty(win_findbuf(PromptBuf()))
    const tw = win_getid()
    SplitPrompt()
    win_gotoid(tw)
  endif
enddef

# 端末用のウィンドウを開き、そこに移る。
# 幅（下に置くときは高さ）を固定する: 他のところでウィンドウを分けたとき 'equalalways' で
# 端末の大きさが揃え直されると、エージェントが描き直して表示が乱れるため。入力欄は、この
# ウィンドウを分けて作るので同じ設定を受け継ぐ。
def ShowTermWindow()
  const layout = util.Get('onsa_chat_layout', 'right')
  if layout == 'bottom'
    execute 'botright new'
    setlocal winfixheight
  elseif layout == 'tab'
    execute 'tabnew'
  else
    botright vertical new
    execute $'vertical resize {util.Get("onsa_chat_width", 80)}'
    setlocal winfixwidth
  endif
enddef

def ShowTerm()
  PlaceWindows()
  execute $'buffer {term_buf}'
enddef

# 版 4 の UUID（claude の --session-id に渡す）
def NewSessionId(): string
  const seed = srand()
  const R = (n: number) => rand(seed) % n
  return printf('%08x-%04x-4%03x-%04x-%08x%04x',
    rand(seed), R(0x10000), R(0x1000), 0x8000 + R(0x4000), rand(seed), R(0x10000))
enddef

# 履歴（§8.8）を開いて、そこに移る。端末の大きさは変えない（描き直しで表示が乱れるため）:
# チャットの外のウィンドウを横に分けて開く。無ければ新しいタブに開く。
def ShowHistory()
  if !Agent().history
    throw $'onsa: エージェント {Agent().name} の履歴は出せません（対応は claude だけ）'
  endif
  const b = chatlog.Buf()
  const wins = win_findbuf(b)
  if !empty(wins)
    win_gotoid(wins[0])
    return
  endif
  const chat_bufs = [PromptBuf(), term_buf, b]
  const others = range(1, winnr('$'))->filter((_, n) => index(chat_bufs, winbufnr(n)) < 0)
  if empty(others)
    execute $'tab sbuffer {b}'
  else
    win_gotoid(win_getid(others[-1]))
    execute $'belowright sbuffer {b}'
  endif
  normal! G
enddef

def ShowPrompt()
  const b = PromptBuf()
  const wins = win_findbuf(b)
  if !empty(wins)
    win_gotoid(wins[0])
    return
  endif
  const tw = win_findbuf(term_buf)
  if !empty(tw)
    win_gotoid(tw[0])
  endif
  SplitPrompt()
enddef

# 今のウィンドウの下に入力欄を開き、そこに移る
def SplitPrompt()
  const b = PromptBuf()
  belowright split
  execute $'resize {util.Get("onsa_chat_prompt_height", 10)}'
  execute $'buffer {b}'
  setlocal filetype=markdown winfixheight
  if !get(b:, 'onsa_chat_maps', false)
    b:onsa_chat_maps = true
    # 挿入モードで送ったら、挿入モードのまま（空になった入力欄に続けて書ける）
    for key in ['<C-c><C-c>', '<C-s>']
      execute $'nnoremap <buffer> <silent> {key} <ScriptCmd>job.Guard(Send)<CR>'
      execute $'inoremap <buffer> <silent> {key} <ScriptCmd>job.Guard(Send)<CR>'
    endfor
    nnoremap <buffer> <silent> q <ScriptCmd>QuitIfEmpty()<CR>
  endif
enddef

def QuitIfEmpty()
  if getline(1, '$') == ['']
    Close()
  else
    feedkeys('q', 'n')
  endif
enddef

export def Close()
  for b in [PromptBuf(), term_buf, util.FindPluginBuffer('onsa-chat://history')]
    if b > 0
      for w in win_findbuf(b)
        util.CloseWindow(w)
      endfor
    endif
  endfor
enddef

# 端末の履歴をさかのぼる: 端末のウィンドウに移り、Terminal-Normal モードに入る。
# 普通のバッファと同じく移動・検索・ヤンクができる。i か a で端末に戻る。
def Log()
  if term_buf <= 0 || !bufexists(term_buf)
    throw 'onsa: エージェントの端末がありません（:Onsa chat）'
  endif
  if empty(win_findbuf(term_buf))
    ShowTerm()
  else
    win_gotoid(win_findbuf(term_buf)[0])
  endif
  if TermRunning() && term_getstatus(term_buf) !~ 'normal'
    feedkeys("\<C-w>N", 'n')
  endif
enddef

def Restart()
  Close()
  if term_buf > 0 && bufexists(term_buf)
    const j = term_getjob(term_buf)
    if j != null_job && job_status(j) == 'run'
      job_stop(j)
    endif
    execute $'silent! bwipeout! {term_buf}'
  endif
  term_buf = -1
  Open()
enddef

# ---------------------------------------------------------------------------
# 送信（§8.4）

export def Send()
  const b = PromptBuf()
  var lines = getbufline(b, 1, '$')
  while !empty(lines) && lines[-1] =~ '^\s*$'
    lines = lines[: -2]
  endwhile
  if empty(lines)
    return
  endif
  const text = join(lines, "\n")
  if !TermRunning()
    Open()
    timer_start(util.Get('onsa_chat_start_delay', 1500), (_) => job.Guard(() => Deliver(text)))
  else
    Deliver(text)
  endif
  history->add(text)
  if util.Get('onsa_chat_clear_after_send', 1)
    deletebufline(b, 1, '$')
  endif
enddef

def Deliver(text: string)
  if !TermRunning()
    throw 'onsa: エージェントが動いていません（:Onsa chat restart）'
  endif
  if Agent().paste == 'line'
    term_sendkeys(term_buf, substitute(text, '\n', ' ', 'g'))
  else
    term_sendkeys(term_buf, "\<Esc>[200~" .. text .. "\<Esc>[201~")
  endif
  const tb = term_buf
  timer_start(util.Get('onsa_chat_submit_delay', 100), (_) => {
    if bufexists(tb)
      term_sendkeys(tb, "\r")
    endif
  })
enddef

export def History(): list<string>
  return history
enddef

# ---------------------------------------------------------------------------
# 文脈の差し込み（§8.5）

def AppendPrompt(lines: list<string>)
  const b = PromptBuf()
  var cur = getbufline(b, 1, '$')
  if cur == ['']
    setbufline(b, 1, lines)
  else
    appendbufline(b, '$', lines)
  endif
  Open()
  const wins = win_findbuf(b)
  if !empty(wins)
    win_execute(wins[0], 'normal! G')
  endif
enddef

def Add(line1: number, line2: number, range: number)
  const path = expand('%:p')
  if &buftype != '' || path == ''
    throw 'onsa: 今のバッファはファイルではありません'
  endif
  var base = getcwd()
  try
    base = util.FindPackage().root
  catch /^onsa:/
  endtry
  const rel = util.Rel(path, base)
  if range > 0
    const lang = &filetype == 'onsa' ? 'onsa' : &filetype
    AppendPrompt([$'`{rel}` の {line1}〜{line2} 行目:', '```' .. lang] + getline(line1, line2) + ['```', ''])
  else
    AppendPrompt([substitute(Agent().file_ref, '{path}', rel, 'g') .. ' '])
  endif
enddef

def AddDiag()
  const pkg = util.FindPackage()
  const l = check.Last(pkg.root)
  if empty(l)
    util.Autowrite(pkg)
    check.Check(pkg, '', (diags) => {
      AppendPrompt(DiagLines(diags))
    })
    return
  endif
  AppendPrompt(DiagLines(l.diags))
enddef

def DiagLines(diags: list<dict<any>>): list<string>
  if empty(diags)
    return ['onsa check の診断はありません。']
  endif
  var out = ['onsa check の診断:']
  for d in diags
    out->add(diag.FormatLine(d))
    for f in d.fixes
      out->add('  fix: ' .. f.title)
    endfor
  endfor
  return out + ['']
enddef

# ---------------------------------------------------------------------------
# ファイルの変更の反映（§8.7）

def StartTimer()
  StopTimer()
  mtimes = {}
  timer = timer_start(util.Get('onsa_chat_checktime_interval', 1000), (_) => Poll(), {repeat: -1})
enddef

def StopTimer()
  if timer >= 0
    timer_stop(timer)
    timer = -1
  endif
enddef

def Poll()
  chatlog.Poll()
  if !TermRunning()
    StopTimer()
    return
  endif
  if mode() =~ '^[ciR]'
    return
  endif
  var reloaded = false
  for info in getbufinfo({bufloaded: 1})
    if info.name == '' || getbufvar(info.bufnr, '&buftype') != '' || !util.IsUnder(info.name, root)
      continue
    endif
    const t = getftime(info.name)
    const key = string(info.bufnr)
    if !has_key(mtimes, key)
      mtimes[key] = t
      continue
    endif
    if t != mtimes[key]
      mtimes[key] = t
      if !info.changed
        setbufvar(info.bufnr, '&autoread', 1)
      endif
      execute $'silent! checktime {info.bufnr}'
      reloaded = true
    endif
  endfor
  if reloaded && util.Get('onsa_chat_check_on_change', 0)
    job.Guard(() => check.Command(''))
  endif
enddef
