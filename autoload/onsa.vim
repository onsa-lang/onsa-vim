vim9script
# :Onsa の入口（SPEC.md §4.2）: サブコマンドの振り分けと補完。

import autoload 'onsa/util.vim'
import autoload 'onsa/check.vim'
import autoload 'onsa/fix.vim'
import autoload 'onsa/run.vim'
import autoload 'onsa/render.vim'
import autoload 'onsa/fmt.vim'
import autoload 'onsa/test.vim'
import autoload 'onsa/init.vim'
import autoload 'onsa/chat.vim'

const subcommands = ['init', 'check', 'fix', 'run', 'render', 'fmt', 'test', 'chat']

export def Command(line1: number, line2: number, range: number, args: string)
  const m = matchlist(args, '^\s*\(\S\+\)\s*\(.*\)$')
  const sub = empty(m) ? '' : m[1]
  const rest = empty(m) ? '' : m[2]
  try
    if sub == 'init'
      init.Command(rest)
    elseif sub == 'check'
      check.Command(rest)
    elseif sub == 'fix'
      fix.Command(rest)
    elseif sub == 'run'
      run.Command(rest)
    elseif sub == 'render'
      render.Command(rest)
    elseif sub == 'fmt'
      fmt.Command(rest)
    elseif sub == 'test'
      test.Command(rest)
    elseif sub == 'chat'
      chat.Command(rest, line1, line2, range)
    elseif sub == 'build'
      util.Warn(':Onsa build はこの版では未実装です（検査は :Onsa check、実行は :Onsa run、音は :Onsa render）')
    else
      throw $'onsa: 知らないサブコマンドです: {sub}（{join(subcommands, " ")}）'
    endif
  catch /^onsa:/
    util.Error(util.ExceptionMessage(v:exception))
  catch
    util.Error($'プラグインの内部エラー: {v:exception} ({v:throwpoint})')
  endtry
enddef

# -complete=customlist
export def Complete(lead: string, cmdline: string, pos: number): list<string>
  const before = strpart(cmdline, 0, pos)
  const words = split(substitute(before, '^\s*\S*Onsa!\?\s*', '', ''), '\s\+', 1)
  if len(words) <= 1
    return Filter(subcommands, lead)
  endif
  const sub = words[0]
  const prev = len(words) >= 2 ? words[-2] : ''
  try
    if sub == 'check'
      return Filter(['--file'], lead)
    elseif sub == 'fix'
      return Filter(['--auto'], lead)
    elseif sub == 'fmt'
      return Filter(['--all'], lead)
    elseif sub == 'test'
      return Filter(['--file'] + test.TestNames(), lead)
    elseif sub == 'chat'
      return len(words) == 2 ? Filter(['open', 'send', 'add', 'diag', 'history', 'log', 'close', 'restart'], lead) : []
    elseif sub == 'render'
      return render.Complete(words, lead)
    endif
  catch
  endtry
  return []
enddef

def Filter(cands: list<string>, lead: string): list<string>
  return copy(cands)->filter((_, c) => stridx(c, lead) == 0)
enddef

# statusline 用（§4.3.4）
export def Status(): string
  return onsa#job#Status()
enddef
