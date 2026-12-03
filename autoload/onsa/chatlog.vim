vim9script
# AI チャットの履歴（SPEC.md §8.8）: エージェントが書く会話の記録を追いかけ、
# onsa-chat://history のバッファに読みやすい形で足していく。端末の表示とは別に残るので、
# 端末の描き直しで消えた過去の出力もさかのぼれる。
#
# 対応する記録は claude の形だけ（~/.claude/projects/*/<セッションID>.jsonl、一行一つの JSON）。
# この形は claude の公開された仕様ではないため、変わったら読めなくなることがある。

import autoload 'onsa/util.vim'

const buf_name = 'onsa-chat://history'

var session = ''        # 追いかけているセッションの ID
var path = ''           # 見つけた記録ファイル（見つかるまで ''）
var tail_job = null_job
var last_role = ''      # 最後に書いた見出し（'user' / 'assistant'）
var last_tool = false   # 最後に書いた行がツールの要約か
var seen: dict<bool> = {}
var roots: list<string> = [] # ツールの要約で、パッケージの下の経路を相対で出すための基準

# 新しいセッションを追いかけ始める（前のは止める）。記録ファイルは Poll() で探す。
export def Start(id: string)
  Stop()
  if session != '' && id != session
    Append(['', '---- エージェントを起動し直しました ----', ''])
  endif
  session = id
  path = ''
  last_role = ''
  seen = {}
enddef

export def Stop()
  if tail_job != null_job && job_status(tail_job) == 'run'
    job_stop(tail_job)
  endif
  tail_job = null_job
enddef

export def Session(): string
  return session
enddef

# 記録ファイルが見つかっていなければ探し、見つかったら追いかけ始める。タイマーから呼ぶ。
export def Poll()
  if session == '' || path != ''
    return
  endif
  const found = glob(ConfigDir() .. '/projects/*/' .. session .. '.jsonl', true, true)
  if empty(found)
    return
  endif
  path = found[0]
  # tail -F: 書き足された行をその都度受け取る（-n +1 で初めから）
  tail_job = job_start(['tail', '-n', '+1', '-F', path], {
    out_mode: 'nl', out_cb: (_, line) => OnLine(line), err_io: 'null', in_io: 'null'})
enddef

def ConfigDir(): string
  return empty($CLAUDE_CONFIG_DIR) ? expand('~/.claude') : $CLAUDE_CONFIG_DIR
enddef

def OnLine(line: string)
  # 内部用の行（API への要求の控えなど。大きいものもある）は {"type": で始まるので、読まずに飛ばす
  if line !~ '^{"parentUuid"'
    return
  endif
  var rec: any
  try
    rec = json_decode(line)
  catch
    return
  endtry
  if type(rec) != v:t_dict
    return
  endif
  const uuid = get(rec, 'uuid', '')
  if uuid != ''
    if has_key(seen, uuid)
      return
    endif
    seen[uuid] = true
  endif
  const lines = Render(rec)
  if !empty(lines)
    Append(lines)
  endif
enddef

# 記録の一行を、履歴のバッファに足す行にする（足すものが無ければ []）。
# 人の指示と、エージェントの本文・ツールの呼び出し（一行の要約）を出す。思考とツールの結果は出さない。
export def Render(rec: dict<any>): list<string>
  const type = get(rec, 'type', '')
  if (type != 'user' && type != 'assistant') || get(rec, 'isSidechain', false) || get(rec, 'isMeta', false)
    return []
  endif
  const msg = get(rec, 'message', {})
  const content = get(msg, 'content', '')
  var body: list<string> = []
  if type == 'user'
    var texts: list<string> = []
    if type(content) == v:t_string
      texts = [content]
    elseif type(content) == v:t_list
      for c in content
        if type(c) == v:t_dict && get(c, 'type', '') == 'text'
          texts->add(get(c, 'text', ''))
        endif
      endfor
    endif
    for t in texts
      # スラッシュコマンドなどの内部の文（<command-name> など）や、差し込まれた注意書きは出さない
      if t =~ '^\s*$' || t =~ '^<\(command-\|local-command-\|system-reminder\)'
        continue
      endif
      body += split(t, "\n", true)
    endfor
  elseif type(content) == v:t_list
    for c in content
      if type(c) != v:t_dict
        continue
      endif
      const kind = get(c, 'type', '')
      if kind == 'text' && get(c, 'text', '') !~ '^\s*$'
        body += split(trim(c.text, "\n"), "\n", true)
      elseif kind == 'tool_use'
        body->add('> ' .. ToolSummary(c))
      endif
    endfor
  endif
  if empty(body)
    return []
  endif
  var out: list<string> = []
  const tool = body[0] =~ '^> '
  if type != last_role
    out += ['', type == 'user' ? '# あなた' : '# エージェント', '']
  elseif !(tool && last_tool)
    # 同じ話し手の続き: ツールの要約が続くときだけ詰め、それ以外は空行で分ける
    out->add('')
  endif
  last_role = type
  last_tool = body[-1] =~ '^> '
  return out + body
enddef

# ツールの呼び出しの一行の要約（例: Edit: autoload/onsa/chat.vim）
def ToolSummary(c: dict<any>): string
  const name = get(c, 'name', '?')
  const input = get(c, 'input', {})
  var detail = ''
  if type(input) == v:t_dict
    for key in ['description', 'file_path', 'notebook_path', 'path', 'pattern', 'url', 'query', 'command', 'prompt']
      if type(get(input, key, 0)) == v:t_string && input[key] != ''
        detail = input[key]
        break
      endif
    endfor
  endif
  detail = substitute(get(split(detail, "\n"), 0, ''), '\s\+$', '', '')
  for r in roots
    if stridx(detail, r .. '/') == 0
      detail = detail[strlen(r) + 1 :]
      break
    endif
  endfor
  if strchars(detail) > 100
    detail = strcharpart(detail, 0, 100) .. '...'
  endif
  return detail == '' ? name : $'{name}: {detail}'
enddef

export def SetRoot(dir: string)
  # 記録の経路はシンボリックリンクを解いた実体のもの（macOS の /var → /private/var など）
  roots = uniq([resolve(dir), dir])
enddef

# ---------------------------------------------------------------------------
# バッファ

export def Buf(): number
  const existed = util.FindPluginBuffer(buf_name) > 0
  const b = util.PluginBuffer(buf_name)
  if !existed
    setbufvar(b, '&filetype', 'markdown')
    setbufvar(b, '&modifiable', 0)
  endif
  return b
enddef

def Append(lines: list<string>)
  const b = Buf()
  # 末尾を見ているウィンドウだけ、足した行についていく（さかのぼって読んでいるときは動かさない）
  const last = getbufinfo(b)[0].linecount
  const follow = win_findbuf(b)->filter((_, w) => line('.', w) >= last)
  setbufvar(b, '&modifiable', 1)
  if getbufline(b, 1, '$') == ['']
    var ls = lines
    while !empty(ls) && ls[0] == ''
      ls = ls[1 :]
    endwhile
    setbufline(b, 1, ls)
  else
    appendbufline(b, '$', lines)
  endif
  setbufvar(b, '&modifiable', 0)
  for w in follow
    win_execute(w, 'normal! G')
  endfor
enddef

# テスト用: 状態を初めに戻す
export def Reset()
  Stop()
  session = ''
  path = ''
  last_role = ''
  last_tool = false
  seen = {}
  roots = []
  const b = util.FindPluginBuffer(buf_name)
  if b > 0
    setbufvar(b, '&modifiable', 1)
    deletebufline(b, 1, '$')
    setbufvar(b, '&modifiable', 0)
  endif
enddef
