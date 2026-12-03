vim9script
# 本物の onsa を使う結合テスト（SPEC.md §11.3、§13 の台本）。
# 環境変数 ONSA に onsa の経路があるときだけ走る（無ければ何も確かめずに通る）。

const has_onsa = !empty($ONSA) && executable($ONSA)
if has_onsa
  g:onsa_command = $ONSA
endif
g:onsa_open_quickfix = 0
g:onsa_render_play = 0

def Pkg(files: dict<list<string>>): string
  const root = tempname()
  g:MakeTree(root, extend({'onsa.toml': ['[package]', 'name = "demo"', 'edition = "2026"']}, files))
  return onsa#util#Abs(root)
enddef

def Idle(): bool
  return empty(onsa#job#Status())
enddef

def Messages(): string
  return execute('messages')
enddef

const good_main = [
  'pub fn add(a: I32, b: I32) -> I32 {',
  '  a + b',
  '}',
  '',
  'pub fn main() {',
  '  let _ = add(1, 2)',
  '}',
  '',
  'test "add" {',
  '  assert add(1, 2) == 3',
  '}',
]

def g:Test_check_reports_diagnostics()
  if !has_onsa | return | endif
  const root = Pkg({'main.onsa': ['pub fn add(a: i32, b: I32) -> I32 {', '  a + b', '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa check
  assert_true(g:WaitFor(Idle))
  const qf = getqflist({title: 0, items: 0})
  assert_equal('Onsa check', qf.title)
  assert_equal('E', qf.items[0].type)
  assert_equal([1, 15, 18], [qf.items[0].lnum, qf.items[0].col, qf.items[0].end_col])
  assert_equal(1, len(sign_getplaced(bufnr(), {group: 'onsa'})[0].signs))
  assert_match('1 件（修正候補あり 1 件）', Messages())
  delete(root, 'rf')
enddef

def g:Test_fix_applies_a_chosen_candidate()
  if !has_onsa | return | endif
  const root = Pkg({'main.onsa': ['pub fn add(a: i32, b: I32) -> I32 {', '  a + b', '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa fix
  assert_true(g:WaitFor(() => Idle() && onsa#util#FindPluginBuffer('onsa://fix') > 0))
  assert_equal('onsafix', &filetype)
  assert_match('E0020', join(getline(1, '$')))
  # 診断の行で 1 を押すと候補 (1) を当てる
  search('^\[1/1\]')
  feedkeys('1', 'xt')
  assert_true(g:WaitFor(() => Idle() && empty(win_findbuf(onsa#util#FindPluginBuffer('onsa://fix')))))
  assert_equal('pub fn add(a: I32, b: I32) -> I32 {', readfile(root .. '/main.onsa')[0])
  assert_equal('pub fn add(a: I32, b: I32) -> I32 {', getbufline(root .. '/main.onsa', 1)[0])
  assert_match('全ての診断が解消しました', Messages())
  delete(root, 'rf')
enddef

def g:Test_auto_fix_stops_at_a_diagnostic_with_two_candidates_and_undo()
  if !has_onsa | return | endif
  const root = Pkg({'main.onsa': [
    'pub fn add(a: i32, b: I32) -> I32 {',
    '  /* 足す */',
    '  a + b * 017',
    '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa fix --auto
  assert_true(g:WaitFor(() => Idle() && !onsa#fix#State().auto && onsa#fix#State().history >= 2, 20000))
  assert_equal([
    'pub fn add(a: I32, b: I32) -> I32 {',
    '  // 足す',
    '  a + b * 017',
    '}'], readfile(root .. '/main.onsa'))
  const st = onsa#fix#State()
  assert_equal(1, len(st.diags))
  assert_equal(2, len(st.diags[0].fixes))
  assert_match('自動修正 2:', join(st.log))
  assert_match('候補が一つだけの診断がありません', join(st.log))
  # 取り消すと、直前の修正（コメント）だけが戻る
  win_gotoid(win_findbuf(onsa#util#FindPluginBuffer('onsa://fix'))[0])
  feedkeys('u', 'xt')
  assert_true(g:WaitFor(() => Idle() && onsa#fix#State().history == 1))
  assert_equal('  /* 足す */', readfile(root .. '/main.onsa')[1])
  assert_equal('  /* 足す */', getbufline(root .. '/main.onsa', 2)[0])
  delete(root, 'rf')
enddef

def g:Test_test_shows_results_and_failures()
  if !has_onsa | return | endif
  const root = Pkg({'main.onsa': good_main + ['', 'test "bad" {', '  assert add(1, 2) == 4', '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa test
  assert_true(g:WaitFor(Idle))
  const out = getbufline(onsa#util#FindPluginBuffer('onsa://test'), 1, '$')
  assert_equal('test main "add" ok', out[0])
  assert_match('^test main "bad" failed at main.onsa:14: assert add(1, 2) == 4', out[1])
  assert_equal('    left: 3', out[2])
  assert_equal('1 passed, 1 failed', out[-1])
  const qf = getqflist({title: 0, items: 0})
  assert_equal('Onsa test', qf.title)
  assert_equal(14, qf.items[0].lnum)
  # フィルタ
  Onsa test add
  assert_true(g:WaitFor(Idle))
  assert_equal(['test main "add" ok', '1 passed, 0 failed'], getbufline(onsa#util#FindPluginBuffer('onsa://test'), 1, '$'))
  delete(root, 'rf')
enddef

def g:Test_fmt_formats_the_buffer_and_keeps_it_saved()
  if !has_onsa | return | endif
  const root = Pkg({'main.onsa': ['pub fn g() -> I32 {', '      return 1', '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa fmt
  assert_true(g:WaitFor(Idle))
  assert_equal(['pub fn g() -> I32 {', '  1', '}'], getline(1, '$'))
  assert_false(&modified)
  # undo で戻せる
  silent undo
  assert_equal('      return 1', getline(2))
  delete(root, 'rf')
enddef

def g:Test_run_reports_success_panic_and_err()
  if !has_onsa | return | endif
  const root = Pkg({'main.onsa': good_main})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa run
  assert_true(g:WaitFor(Idle))
  assert_match('main は正常に終了しました', Messages())
  # assert の失敗
  setline(6, '  let x = add(1, 2)')
  append(6, '  assert x == 4')
  write
  Onsa run
  assert_true(g:WaitFor(Idle))
  assert_match('main が panic しました: assert x == 4', Messages())
  const out = getbufline(onsa#util#FindPluginBuffer('onsa://run'), 1, '$')
  assert_match('left: 3', join(out))
  assert_equal('Onsa run', getqflist({title: 0}).title)
  assert_equal(7, getqflist()[0].lnum)
  # Err を返す
  writefile(['pub enum AppError {', '  Bad,', '}', '', 'pub fn main() -> Result[(), AppError] {', '  Err(AppError.Bad)', '}'], root .. '/main.onsa')
  edit!
  Onsa run
  assert_true(g:WaitFor(Idle))
  assert_match('main が Err を返しました', Messages())
  # 元のパッケージに何も残さない
  assert_equal(['main.onsa', 'onsa.toml'], sort(readdir(root)))
  delete(root, 'rf')
enddef

def g:Test_run_enters_fix_and_continues()
  if !has_onsa | return | endif
  g:onsa_run_on_error = 'auto'
  const root = Pkg({'main.onsa': ['pub fn add(a: i32, b: I32) -> I32 {', '  a + b', '}', '', 'pub fn main() {', '  let _ = add(1, 2)', '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa run
  assert_true(g:WaitFor(() => Idle() && Messages() =~ 'main は正常に終了しました', 20000))
  assert_equal('pub fn add(a: I32, b: I32) -> I32 {', readfile(root .. '/main.onsa')[0])
  unlet g:onsa_run_on_error
  delete(root, 'rf')
enddef

def g:Test_init_creates_a_project()
  if !has_onsa | return | endif
  const dir = tempname()
  mkdir(dir, 'p')
  const save = getcwd()
  execute 'cd ' .. fnameescape(dir)
  Onsa init demo_proj
  assert_true(g:WaitFor(Idle))
  assert_true(filereadable(dir .. '/demo_proj/onsa.toml'))
  assert_true(filereadable(dir .. '/demo_proj/main.onsa'))
  assert_equal('main.onsa', expand('%:t'))
  assert_equal('onsa', &filetype)
  assert_equal(resolve(dir .. '/demo_proj'), resolve(getcwd()))
  assert_match('demo_proj を作りました', Messages())
  # 既にあれば止める
  execute 'cd ' .. fnameescape(dir)
  Onsa init demo_proj
  assert_match('既にあります', Messages())
  execute 'cd ' .. fnameescape(save)
  delete(dir, 'rf')
enddef

const flows = [
  'use std.math.{floor, sin}',
  '',
  'pub flow tone(freq: F32 at block, gain: F32 at block) -> F32 at sample {',
  '  let ph = prev~(^next)',
  '  let next = ph + (freq / sample_rate()) - floor(ph + (freq / sample_rate()))',
  '  gain * sin(2.0 * F32.PI * ph)',
  '}',
  '',
  'pub flow lp(x: F32 at sample, p: F32 at block) -> F32 at sample {',
  '  let y = (1.0 - p) * x + p * prev~(^y)',
  '  y',
  '}',
]

def WavFrames(path: string): number
  # 16 ビット PCM の data の大きさ / (2 * ch)
  const b = readblob(path)
  const ch = b[22] + b[23] * 256
  const size = b[40] + b[41] * 256 + b[42] * 65536 + b[43] * 16777216
  return size / (2 * ch)
enddef

def g:Test_render_writes_wav_for_a_generator_and_an_effect()
  if !has_onsa || !executable('cc') | return | endif
  const root = Pkg({'main.onsa': flows})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  g:onsa_render_seconds = 0.5
  Onsa render lp~(tone~(220.0, 0.5), 0.5)
  assert_true(g:WaitFor(Idle, 60000))
  assert_match('onsa render: flow → target/onsa-vim/render.wav（0.5 秒、1 ch', Messages())
  assert_equal(24000, WavFrames(root .. '/target/onsa-vim/render.wav'))
  # エフェクト: テスト信号を通し、原音も書く。sweep も使う
  Onsa render --in noise --ab --tail 0.25 lp~(input, 0.5 + (0.49 * sweep))
  assert_true(g:WaitFor(Idle, 60000))
  assert_match('onsa render: noise → target/onsa-vim/render.wav（0.8 秒', Messages())
  assert_equal(36000, WavFrames(root .. '/target/onsa-vim/render.wav'))
  assert_equal(36000, WavFrames(root .. '/target/onsa-vim/render_dry.wav'))
  # 式の誤り
  Onsa render lp~(tone~(220.0), 0.5)
  assert_true(g:WaitFor(Idle, 60000))
  assert_match('式の誤り', Messages())
  # 元のパッケージには target/ だけが増える
  assert_equal(['main.onsa', 'onsa.toml', 'target'], sort(readdir(root)))
  unlet g:onsa_render_seconds
  delete(root, 'rf')
enddef

def g:Test_render_converts_an_audio_file()
  if !has_onsa || !executable('cc') || !executable('afconvert') | return | endif
  const root = Pkg({'main.onsa': flows})
  # 16 ビット・ステレオ・44.1 kHz の WAV（0.1 秒の無音）を作る
  const frames = 4410
  var bytes: list<number> = [0x52, 0x49, 0x46, 0x46] + Le32(36 + frames * 4)
    + [0x57, 0x41, 0x56, 0x45, 0x66, 0x6D, 0x74, 0x20] + Le32(16)
    + [1, 0, 2, 0] + Le32(44100) + Le32(44100 * 4) + [4, 0, 16, 0]
    + [0x64, 0x61, 0x74, 0x61] + Le32(frames * 4)
  bytes += repeat([0], frames * 4)
  writefile(list2blob(bytes), root .. '/in.wav')
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa render --in in.wav --tail 0 lp~(input, 0.9)
  assert_true(g:WaitFor(Idle, 60000))
  assert_match('2 ch', Messages())
  assert_equal(4800, WavFrames(root .. '/target/onsa-vim/render.wav'))
  delete(root, 'rf')
enddef

def Le32(n: number): list<number>
  return [n % 256, (n / 256) % 256, (n / 65536) % 256, (n / 16777216) % 256]
enddef

def g:Test_chat_sends_the_prompt_to_the_terminal()
  # エージェントの代わりに cat を使う（onsa は要らない）
  g:onsa_chat_agents = {cat: {cmd: ['cat'], paste: 'line', primer_args: []}}
  g:onsa_chat_agent = 'cat'
  g:onsa_chat_start_delay = 50
  g:onsa_chat_submit_delay = 10
  const root = Pkg({'main.onsa': good_main})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  # 選んだ行を入力欄に足す
  :2,3Onsa chat add
  const pb = onsa#util#FindPluginBuffer('onsa-chat://prompt')
  assert_true(pb > 0)
  assert_equal(['`main.onsa` の 2〜3 行目:', '```onsa', '  a + b', '}', '```', ''], getbufline(pb, 1, '$'))
  deletebufline(pb, 1, '$')
  setbufline(pb, 1, ['hello onsa'])
  Onsa chat send
  const tb = bufnr('onsa-chat://agent')
  assert_true(g:WaitFor(() => tb > 0 && join(getbufline(tb, 1, '$')) =~ 'hello onsa', 3000))
  assert_equal([''], getbufline(pb, 1, '$'))
  assert_equal(['hello onsa'], onsa#chat#History())
  # 挿入モードで <C-s> で送ると、挿入モードのまま続けて書ける
  win_gotoid(win_findbuf(pb)[0])
  feedkeys("isecond\<C-s>next\<Esc>", 'xt')
  assert_true(g:WaitFor(() => join(getbufline(tb, 1, '$')) =~ 'second', 3000))
  assert_equal(['hello onsa', 'second'], onsa#chat#History())
  assert_equal(['next'], getbufline(pb, 1, '$'))
  deletebufline(pb, 1, '$')
  # 入力欄は端末より先に作るので、端末は起動したときの大きさのまま
  const tw = win_findbuf(tb)[0]
  assert_equal(winheight(tw), term_getsize(tb)[0])
  # 履歴をさかのぼる: 端末のウィンドウに移り、Terminal-Normal モードに入る
  Onsa chat log
  feedkeys('', 'x')
  assert_equal(tb, bufnr())
  assert_match('normal', term_getstatus(tb))
  # 閉じたときの BufEnter で :redir を使う設定（neosnippet など）でも閉じられる（E930 にならない）
  augroup onsa_test_redir
    autocmd!
    autocmd BufEnter * redir => g:onsa_test_redir_out | redir END
  augroup END
  Onsa chat close
  autocmd! onsa_test_redir
  assert_equal([], win_findbuf(tb) + win_findbuf(pb))
  execute $'bwipeout! {tb}'
  unlet g:onsa_chat_agents g:onsa_chat_agent g:onsa_chat_start_delay g:onsa_chat_submit_delay
  delete(root, 'rf')
enddef

def g:Test_chat_close_then_quit_stops_the_agent()
  # :Onsa chat close はエージェントを動かしたまま閉じる。そのまま :q 一回で終えられること
  # （E947 にならず、止めたエージェントの端末も開かない）。
  # 子の Vim で確かめる（テストの Vim は終えられないため）。
  const dir = tempname()
  mkdir(dir, 'p')
  const out = dir .. '/out.txt'
  writefile([
    'vim9script',
    $'set runtimepath^={fnameescape(g:onsa_test_repo)}',
    'runtime plugin/onsa.vim',
    'set nomore noswapfile hidden',
    "g:onsa_chat_agents = {sleep: {cmd: ['sleep', '100'], primer_args: []}}",
    "g:onsa_chat_agent = 'sleep'",
    'Onsa chat',
    'Onsa chat close',
    'try',
    '  q',
    'catch',
    $'  writefile([v:exception], {string(out)})',
    'endtry',
    $'writefile(["終わらずに残った: " .. bufname()], {string(out)}, "a")',
    'qa!',
  ], dir .. '/child.vim')
  system($'cd {shellescape(dir)} && vim -Nu NONE -i NONE -es -S child.vim </dev/null')
  assert_false(filereadable(out), filereadable(out) ? join(readfile(out)) : '')
  delete(dir, 'rf')
enddef

def g:Test_chat_history_follows_the_transcript()
  # claude の代わりに、claude と同じ形の記録を書いてから cat になる sh を使う
  const dir = tempname()
  mkdir(dir, 'p')
  const script = dir .. '/fake-agent.sh'
  writefile([
    'id=$2',
    'd="$CLAUDE_CONFIG_DIR/projects/-fake"',
    'mkdir -p "$d"',
    'f="$d/$id.jsonl"',
    'echo ''{"type":"mode","mode":"normal"}'' >> "$f"',
    'echo ''{"parentUuid":null,"type":"user","uuid":"u1","message":{"role":"user","content":"こんにちは"}}'' >> "$f"',
    'echo ''{"parentUuid":"u1","type":"assistant","uuid":"a1","message":{"role":"assistant","content":[{"type":"text","text":"はい。"}]}}'' >> "$f"',
    'echo ''{"parentUuid":"a1","type":"assistant","uuid":"a2","message":{"role":"assistant","content":[{"type":"tool_use","name":"Edit","input":{"file_path":"''"$PWD"''/main.onsa"}}]}}'' >> "$f"',
    'exec cat',
  ], script)
  const saved_config = $CLAUDE_CONFIG_DIR
  $CLAUDE_CONFIG_DIR = dir .. '/config'
  g:onsa_chat_agents = {fake: {cmd: ['sh', script], session_args: ['--session-id', '{id}'], history: true,
    paste: 'line', primer_args: []}}
  g:onsa_chat_agent = 'fake'
  g:onsa_chat_checktime_interval = 50
  # テストの画面は 80 桁なので、チャットを細くして編集用のウィンドウに余裕を持たせる
  g:onsa_chat_width = 30
  onsa#chatlog#Reset()
  const root = Pkg({'main.onsa': good_main})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa chat
  const tb = bufnr('onsa-chat://agent')
  const hb = onsa#chatlog#Buf()
  const expected = ['# あなた', '', 'こんにちは', '', '# エージェント', '', 'はい。', '', '> Edit: main.onsa']
  assert_true(g:WaitFor(() => getbufline(hb, 1, '$') == expected, 3000), string(getbufline(hb, 1, '$')))
  # セッションの ID は UUID の形で、記録ファイルの名前になる
  assert_match('^\x\{8}-\x\{4}-4\x\{3}-[89ab]\x\{3}-\x\{12}$', onsa#chatlog#Session())
  # 履歴を開いても端末の大きさは変わらない（描き直しで表示が乱れないよう）
  const size = term_getsize(tb)
  const width = winwidth(win_findbuf(tb)[0])
  Onsa chat history
  assert_equal(hb, bufnr())
  assert_equal(width, winwidth(win_findbuf(tb)[0]))
  assert_equal(size, term_getsize(tb))
  # 起動し直すと区切りを入れ、新しいセッションの記録を続けて足す
  Onsa chat restart
  assert_true(g:WaitFor(() => count(getbufline(hb, 1, '$'), 'こんにちは') == 2, 3000), string(getbufline(hb, 1, '$')))
  assert_notequal(-1, index(getbufline(hb, 1, '$'), '---- エージェントを起動し直しました ----'))
  Onsa chat close
  assert_equal([], win_findbuf(hb))
  execute $'silent! bwipeout! {bufnr("onsa-chat://agent")}'
  onsa#chatlog#Reset()
  $CLAUDE_CONFIG_DIR = saved_config
  unlet g:onsa_chat_agents g:onsa_chat_agent g:onsa_chat_checktime_interval g:onsa_chat_width
  delete(root, 'rf')
  delete(dir, 'rf')
enddef

def g:Test_chat_agent_command_includes_the_primer()
  unlet! g:onsa_chat_agents g:onsa_chat_agent
  if !executable('claude')
    return
  endif
  const cmd = onsa#chat#AgentCommand()
  assert_equal('--append-system-prompt', cmd[-2])
  assert_match('Onsa 言語の要約', cmd[-1])
enddef

def g:Test_fix_preview_and_explain_popups()
  if !has_onsa | return | endif
  const root = Pkg({'main.onsa': ['pub fn add(a: i32, b: I32) -> I32 {', '  a + b', '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  Onsa fix
  assert_true(g:WaitFor(() => Idle() && onsa#util#FindPluginBuffer('onsa://fix') > 0))
  search('^  (1)')
  feedkeys('p', 'xt')
  var ids = popup_list()
  assert_equal(1, len(ids))
  const diff = join(getbufline(winbufnr(ids[0]), 1, '$'), "\n")
  assert_match('- 1: pub fn add(a: i32', diff)
  assert_match('+ 1: pub fn add(a: I32', diff)
  popup_clear()
  feedkeys('K', 'xt')
  assert_true(g:WaitFor(() => Idle() && !empty(popup_list())))
  assert_match('E0020', join(getbufline(winbufnr(popup_list()[0]), 1, '$')) .. popup_getoptions(popup_list()[0]).title)
  popup_clear()
  # プレビュー: カーソルを動かすと、元のウィンドウで範囲を強調する
  search('^\[1/1\]')
  doautocmd <nomodeline> CursorMoved
  const src = win_findbuf(onsa#util#BufNr(root .. '/main.onsa'))[0]
  assert_equal(1, len(getmatches(src)->filter((_, m) => m.group == 'OnsaFixPreview')))
  delete(root, 'rf')
enddef

def g:Test_fmt_on_save()
  if !has_onsa | return | endif
  g:onsa_fmt_on_save = 1
  const root = Pkg({'main.onsa': ['pub fn g() -> I32 {', '  1', '}']})
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  setline(2, '        return 1')
  write
  assert_true(g:WaitFor(Idle))
  assert_equal(['pub fn g() -> I32 {', '  1', '}'], getline(1, '$'))
  assert_equal(['pub fn g() -> I32 {', '  1', '}'], readfile(root .. '/main.onsa'))
  assert_false(&modified)
  unlet g:onsa_fmt_on_save
  delete(root, 'rf')
enddef
