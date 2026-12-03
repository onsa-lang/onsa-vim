vim9script
# 外部コマンドの非同期実行（SPEC.md §4.3.4）。
#
# 同じ名前のジョブが動いていれば止めてから始め、古い方の結果は捨てる。
# 標準出力と標準エラーを別々に集め、チャンネルが閉じてプロセスも終わったら、
# {out, err, status, cmd} をコールバックに渡す。コールバックの中の 'onsa:' の例外は
# メッセージにする。

import autoload 'onsa/util.vim'

var running: dict<dict<any>> = {}
var generation = 0

export def Start(name: string, cmd: list<string>, cwd: string, Callback: func(dict<any>), opts: dict<any> = {})
  Stop(name)
  generation += 1
  const my = generation
  var st: dict<any> = {out: [], err: [], status: -1, closed: false, exited: false}
  const label: string = get(opts, 'label', name)

  var Finish = () => {
    if !st.closed || !st.exited
      return
    endif
    if !has_key(running, name) || running[name].gen != my
      return
    endif
    remove(running, name)
    redrawstatus!
    Invoke(Callback, {out: join(st.out, "\n"), err: join(st.err, "\n"), status: st.status, cmd: cmd})
  }

  var jopts: dict<any> = {
    in_io: 'null',
    out_cb: (_, msg) => {
      st.out->add(msg)
    },
    err_cb: (_, msg) => {
      st.err->add(msg)
    },
    close_cb: (_) => {
      st.closed = true
      Finish()
    },
    exit_cb: (_, status) => {
      st.status = status
      st.exited = true
      Finish()
    },
  }
  if cwd != ''
    jopts.cwd = cwd
  endif
  if has_key(opts, 'env')
    jopts.env = opts.env
  endif
  const job = job_start(cmd, jopts)
  if job_status(job) == 'fail'
    throw $'onsa: コマンドを実行できません: {cmd[0]}'
  endif
  running[name] = {job: job, gen: my, label: label}
  if !get(opts, 'quiet', false)
    echo $'onsa {label} 実行中…'
  endif
  redrawstatus!
enddef

# onsa のサブコマンドを、パッケージのルートを作業ディレクトリにして実行する
export def Onsa(name: string, args: list<string>, cwd: string, Callback: func(dict<any>), opts: dict<any> = {})
  Start(name, util.OnsaCommand() + args, cwd, Callback, opts)
enddef

export def Stop(name: string)
  if has_key(running, name)
    const job = running[name].job
    remove(running, name)
    if job_status(job) == 'run'
      job_stop(job)
    endif
  endif
enddef

export def IsRunning(name: string): bool
  return has_key(running, name)
enddef

# statusline 用: 動いているジョブの名前（無ければ ''）
export def Status(): string
  if empty(running)
    return ''
  endif
  return 'onsa: ' .. join(values(running)->mapnew((_, r) => r.label), ', ') .. '…'
enddef

# コールバックを呼び、例外をメッセージにする（非同期の文脈では誰も捕まえないため）
export def Invoke(Callback: func(dict<any>), arg: dict<any>)
  try
    Callback(arg)
  catch /^onsa:/
    util.Error(util.ExceptionMessage(v:exception))
  catch
    util.Error($'プラグインの内部エラー: {v:exception} ({v:throwpoint})')
  endtry
enddef

# 引数の無いコールバックを、例外をメッセージにして呼ぶ
export def Guard(F: func())
  try
    F()
  catch /^onsa:/
    util.Error(util.ExceptionMessage(v:exception))
  catch
    util.Error($'プラグインの内部エラー: {v:exception} ({v:throwpoint})')
  endtry
enddef
