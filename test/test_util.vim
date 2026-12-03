vim9script
# パッケージの特定・ファイルの列挙・マニフェスト・各コマンドの純粋な部分

def g:Test_find_package_with_manifest_and_nested()
  const root = tempname()
  g:MakeTree(root, {
    'onsa.toml': ['[package]', 'name = "demo"', 'edition = "2026"'],
    'dsp/gain.onsa': ['fn f() {}'],
    'sub/onsa.toml': ['[package]', 'name = "sub"', 'edition = "2026"'],
    'sub/x.onsa': ['fn g() {}'],
  })
  const p = onsa#util#FindPackage(root .. '/dsp/gain.onsa')
  assert_equal(onsa#util#Abs(root), p.root)
  assert_equal('demo', p.name)
  assert_false(p.single)
  const s = onsa#util#FindPackage(root .. '/sub/x.onsa')
  assert_equal(onsa#util#Abs(root .. '/sub'), s.root)
  delete(root, 'rf')
enddef

def g:Test_find_package_single_file_and_none()
  const dir = tempname()
  g:MakeTree(dir, {'solo.onsa': ['fn f() {}'], 'readme.txt': ['x']})
  const p = onsa#util#FindPackage(dir .. '/solo.onsa')
  assert_true(p.single)
  assert_equal(onsa#util#Abs(dir .. '/solo.onsa'), p.file)
  assert_equal('solo', p.name)
  assert_fails('onsa#util#FindPackage("' .. dir .. '/readme.txt")', 'onsa:')
  delete(dir, 'rf')
enddef

def g:Test_collect_files_follows_the_package_rules()
  const root = tempname()
  g:MakeTree(root, {
    'onsa.toml': ['[package]', 'name = "demo"', 'edition = "2026"'],
    'main.onsa': [''],
    'dsp/gain.onsa': [''],
    'dsp/tests/t.onsa': [''],
    'tests/t.onsa': [''],
    'target/x/y.onsa': [''],
    '.hidden/h.onsa': [''],
    'nested/onsa.toml': ['[package]'],
    'nested/n.onsa': [''],
    'notes.txt': [''],
  })
  const files = onsa#util#CollectFiles(onsa#util#FindPackage(root .. '/main.onsa'))
  assert_equal(['dsp/gain.onsa', 'dsp/tests/t.onsa', 'main.onsa'], files)
  delete(root, 'rf')
enddef

def g:Test_read_manifest()
  const f = tempname()
  writefile([
    '# comment',
    '[package]',
    'name = "voice"   # trailing',
    'edition = "2026"',
    '',
    '[export]',
    'prefix = "vc_"',
    '',
    '[targets.host]',
    'kind = "staticlib"',
    'platform = "host"',
    '[targets.web]',
    'kind = "source"',
    '[[plugin]]',
    'name = "not the package"',
  ], f)
  const m = onsa#util#ReadManifest(f)
  assert_equal('voice', m.name)
  assert_true(m.has_export)
  assert_equal('vc_', m.export_prefix)
  assert_equal({host: {kind: 'staticlib'}, web: {kind: 'source'}}, m.targets)
  delete(f)
enddef

def g:Test_module_path_and_unique_module()
  const pkg = {root: '/r', single: false, file: ''}
  assert_equal('dsp.gain', onsa#util#ModulePath('/r/dsp/gain.onsa', pkg))
  assert_equal('main', onsa#util#ModulePath('/r/main.onsa', pkg))
  assert_equal('onsa_vim_run', onsa#util#UniqueModule(['main.onsa'], 'onsa_vim_run'))
  assert_equal('onsa_vim_run_3', onsa#util#UniqueModule(['onsa_vim_run.onsa', 'onsa_vim_run_2.onsa'], 'onsa_vim_run'))
enddef

def g:Test_copy_package_single_file_adds_manifest()
  const dir = tempname()
  g:MakeTree(dir, {'solo.onsa': ['pub fn main() {', '}']})
  const dest = tempname()
  const files = onsa#util#CopyPackage(onsa#util#FindPackage(dir .. '/solo.onsa'), dest)
  assert_equal(['solo.onsa'], files)
  assert_equal(['pub fn main() {', '}'], readfile(dest .. '/solo.onsa'))
  assert_match('name = "onsa_vim_run_pkg"', join(readfile(dest .. '/onsa.toml')))
  delete(dir, 'rf')
  delete(dest, 'rf')
enddef

def g:Test_include_expr_maps_use_paths()
  const root = tempname()
  g:MakeTree(root, {
    'onsa.toml': ['[package]', 'name = "demo"', 'edition = "2026"'],
    'main.onsa': ['use dsp.filters.{lp}'],
    'dsp/filters.onsa': ['pub flow lp() -> F32 at sample {', '  0.0', '}'],
  })
  execute 'edit ' .. fnameescape(root .. '/main.onsa')
  assert_equal(onsa#util#Abs(root) .. '/dsp/filters.onsa', onsa#util#IncludeExpr('dsp.filters.'))
  assert_equal(onsa#util#Abs(root) .. '/dsp/filters.onsa', onsa#util#IncludeExpr('dsp.filters.lp'))
  assert_equal('nothing.here', onsa#util#IncludeExpr('nothing.here'))
  delete(root, 'rf')
enddef

# --- init -------------------------------------------------------------------

def g:Test_init_name_rules()
  assert_equal('', onsa#init#CheckName('demo'))
  assert_equal('', onsa#init#CheckName('my_synth2'))
  assert_equal('', onsa#init#CheckName('match_'))
  assert_notequal('', onsa#init#CheckName('Demo'))
  assert_notequal('', onsa#init#CheckName('my-synth'))
  assert_notequal('', onsa#init#CheckName('_x'))
  assert_notequal('', onsa#init#CheckName('a__b'))
  assert_notequal('', onsa#init#CheckName('std'))
  assert_notequal('', onsa#init#CheckName('2fast'))
  assert_equal('my_synth', onsa#init#Suggest('MySynth'))
  assert_equal('my_synth', onsa#init#Suggest('my-synth'))
enddef

def g:Test_init_template_files()
  const files = onsa#init#Files('demo')
  assert_equal(['.gitignore', 'main.onsa', 'onsa.toml'], sort(keys(files)))
  assert_equal('name = "demo"', files['onsa.toml'][1])
enddef

# --- test -------------------------------------------------------------------

def g:Test_full_test_name_quoting()
  assert_equal('dsp.voice "decays"', onsa#test#FullName('dsp.voice', 'decays'))
  assert_equal('m "a \"b\" {{c}} \\d"', onsa#test#FullName('m', 'a "b" {c} \d'))
enddef

# --- run --------------------------------------------------------------------

def g:Test_run_harness_forms()
  assert_equal(['use main.main', '', 'test "run" {', '  let _ = main()', '}'],
    onsa#run#Harness('main', false))
  const r = onsa#run#Harness('app', true)
  assert_equal('use app.main', r[0])
  assert_match('Err(_) => panic("main returned Err")', join(r))
enddef

def g:Test_run_find_main()
  const root = tempname()
  g:MakeTree(root, {
    'onsa.toml': ['[package]', 'name = "demo"', 'edition = "2026"'],
    'main.onsa': ['/// doc', 'pub fn main() -> Result[(), AppError] {', '  Ok(())', '}'],
    'dsp/main.onsa': ['pub fn main() {', '}'],
  })
  const m = onsa#run#FindMain(onsa#util#FindPackage(root .. '/main.onsa'))
  assert_equal('main', m.module)
  assert_true(m.result)
  writefile(['priv fn main() {', '}'], root .. '/main.onsa')
  assert_fails('onsa#run#FindMain(onsa#util#FindPackage("' .. root .. '/main.onsa"))', 'priv')
  delete(root, 'rf')
enddef

# --- render -----------------------------------------------------------------

def g:Test_render_parse_args()
  var o = onsa#render#ParseArgs('--in noise --ab --tail 1.5 lp~(input, 0.5 + (0.49 * sweep))')
  assert_equal('noise', o.in)
  assert_true(o.ab)
  assert_equal(1.5, o.tail)
  assert_equal(-1.0, o.seconds)
  assert_equal('lp~(input, 0.5 + (0.49 * sweep))', o.expr)
  o = onsa#render#ParseArgs('tone~(220.0, 0.5)')
  assert_equal('', o.in)
  assert_equal('tone~(220.0, 0.5)', o.expr)
  assert_fails('onsa#render#ParseArgs("--bogus x")', 'onsa:')
  assert_fails('onsa#render#ParseArgs("--tail x lp~(input, 0.5)")', 'onsa:')
enddef

def g:Test_render_names_in_expression()
  const lines = [
    'use std.math.sin',
    'const GAIN: F32 = 0.5',
    'pub flow tone(freq: F32 at block) -> F32 at sample {',
    '  sin(freq)',
    '}',
    'flow lp(x: F32 at sample, p: F32 at block) -> F32 at sample {',
    '  x',
    '}',
    'priv rt fn shape(x: F32) -> F32 {',
    '  x',
    '}',
    'test "x" {',
    '}',
  ]
  const top = onsa#render#TopLevelNames(lines)
  assert_equal(['GAIN', 'lp', 'shape', 'tone'], top)
  assert_equal(['GAIN', 'lp', 'shape', 'tone'],
    onsa#render#ExprNames('shape(lp~(tone~(220.0, GAIN), 0.5 + (0.4 * sweep))) * input.x', top))
  assert_true(onsa#render#UsesName('lp~(input, 0.5)', 'input'))
  assert_false(onsa#render#UsesName('a.input', 'input'))
  assert_true(onsa#render#UsesName('lp~(x, sweep)', 'sweep'))
enddef

def g:Test_render_default_expression_from_cursor_flow()
  const lines = [
    'pub flow tone() -> F32 at sample {',
    '  0.0',
    '}',
    '',
    'pub flow fx(',
    '  @param(min: 0.0, max: 1.0, default: 0.5)',
    '  x: F32 at sample,',
    ') -> F32 at sample {',
    '  x',
    '}',
    'pub flow mix(a: F32 at sample, b: F32 at block) -> F32 at sample {',
    '  a',
    '}',
  ]
  assert_equal('tone~()', onsa#render#DefaultExpr(lines, 2, false))
  assert_equal('', onsa#render#DefaultExpr(lines, 2, true))
  assert_equal('fx~(input)', onsa#render#DefaultExpr(lines, 9, true))
  assert_equal('', onsa#render#DefaultExpr(lines, 9, false))
  assert_equal('', onsa#render#DefaultExpr(lines, 12, true))
enddef

def g:Test_render_wrapper_forms()
  assert_equal(['@export', 'pub flow preview() -> F32 at sample {', '  tone~()', '}'],
    onsa#render#Wrapper('main', [], 'tone~()', false, false))
  const w = onsa#render#Wrapper('dsp.fx', ['lp', 'tone'], 'lp~(input, sweep)', true, true)
  assert_equal('use dsp.fx.{lp, tone}', w[0])
  assert_equal([
    'pub flow preview(',
    '  input: F32 at sample,',
    '  @param(min: 0.0, max: 1.0, default: 0.0)',
    '  sweep: F32 at block,',
    ') -> F32 at sample {',
    '  lp~(input, sweep)',
    '}'], w[3 :])
  assert_equal('use m.lp', onsa#render#Wrapper('m', ['lp'], 'lp~(input, 0.5)', true, false)[0])
enddef

def g:Test_render_header_names_and_host_source()
  const header = [
    '#define OV_ONSA_VIM_OUT__SIZE      44',
    '#define OV_ONSA_VIM_OUT__BULK_SIZE 0',
    '#define OV_ONSA_VIM_OUT__ALIGN     4',
    'int  ov_onsa_vim_out__init(ov_onsa_vim_out_* s, void* bulk, float sample_rate);',
  ]
  assert_equal({fn: 'ov_onsa_vim_out_', macro: 'OV_ONSA_VIM_OUT_'}, onsa#render#HeaderNames(header))
  const src = join(onsa#render#HostSource('ov_x.h', 'ov_x', 'OV_X'), "\n")
  assert_match('#include "ov_x.h"', src)
  assert_match('ov_x_process', src)
  assert_notmatch('@@', src)
enddef

def g:Test_render_parse_result()
  const r = onsa#render#ParseResult("rate=48000 ch=2 frames=72000 peak=0.491630 clipped=0 nan=0 truncated=1\n")
  assert_equal(48000, r.rate)
  assert_equal(2, r.ch)
  assert_equal(0.49163, r.peak)
  assert_equal(1, r.truncated)
enddef

# --- 補完 -------------------------------------------------------------------

def g:Test_complete_subcommands()
  assert_equal(['check', 'chat'], onsa#Complete('ch', 'Onsa ch', 7))
  assert_equal(['--auto'], onsa#Complete('', 'Onsa fix ', 9))
  assert_true(index(onsa#Complete('', 'Onsa render --in ', 17), 'noise') >= 0)
enddef

def g:Test_chat_history_render()
  onsa#chatlog#Reset()
  onsa#chatlog#SetRoot('/pkg')
  const R = (rec) => onsa#chatlog#Render(rec)
  const User = (content) => ({type: 'user', uuid: 'x', message: {role: 'user', content: content}})
  const Asst = (blocks) => ({type: 'assistant', uuid: 'x', message: {role: 'assistant', content: blocks}})
  assert_equal(['', '# あなた', '', 'voice の', 'flow を直して'], R(User("voice の\nflow を直して")))
  # 思考は出さない。本文は見出しの下に、ツールの要約は詰めて続ける
  assert_equal([], R(Asst([{type: 'thinking', thinking: '...'}])))
  assert_equal(['', '# エージェント', '', 'はい。'], R(Asst([{type: 'text', text: "はい。\n"}])))
  assert_equal(['', '> Edit: src/main.onsa'], R(Asst([{type: 'tool_use', name: 'Edit', input: {file_path: '/pkg/src/main.onsa'}}])))
  assert_equal(['> Bash: テストを実行する'], R(Asst([{type: 'tool_use', name: 'Bash', input: {command: 'onsa test', description: 'テストを実行する'}}])))
  assert_equal(['> TodoWrite'], R(Asst([{type: 'tool_use', name: 'TodoWrite', input: {todos: []}}])))
  assert_equal(['', '直しました。'], R(Asst([{type: 'text', text: '直しました。'}])))
  # ツールの結果、内部の文、補助のエージェントの記録は出さない
  assert_equal([], R(User([{type: 'tool_result', content: 'ok'}])))
  assert_equal([], R(User('<command-name>/clear</command-name>')))
  assert_equal([], R(extend(User('hi'), {isSidechain: true})))
  assert_equal([], R({type: 'attachment'}))
  assert_equal(['', '# あなた', '', 'ありがとう'], R(User([{type: 'text', text: 'ありがとう'}])))
  onsa#chatlog#Reset()
enddef
