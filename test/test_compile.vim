vim9script
# Vim9 script は関数を初めて呼ぶまでコンパイルしないので、全ての autoload のスクリプトに
# defcompile を足した写しを読み込み、文法と型の誤りを先に見つける。

def g:Test_all_autoload_scripts_compile()
  const repo: string = g:onsa_test_repo
  const tmp = tempname()
  mkdir(tmp .. '/autoload/onsa', 'p')
  mkdir(tmp .. '/templates', 'p')
  const files = [repo .. '/autoload/onsa.vim'] + glob(repo .. '/autoload/onsa/*.vim', true, true)
  for f in files
    const rel = f[len(repo) + 1 :]
    writefile(readfile(f) + ['', 'defcompile'], tmp .. '/' .. rel)
  endfor
  writefile(readfile(repo .. '/templates/render_host.c'), tmp .. '/templates/render_host.c')
  const save_rtp = &runtimepath
  execute 'set runtimepath^=' .. fnameescape(tmp)
  try
    for f in files
      const rel = f[len(repo) + 1 :]
      try
        execute 'source ' .. fnameescape(tmp .. '/' .. rel)
      catch
        assert_report($'{rel}: {v:exception}')
      endtry
    endfor
  finally
    &runtimepath = save_rtp
    delete(tmp, 'rf')
  endtry
enddef
