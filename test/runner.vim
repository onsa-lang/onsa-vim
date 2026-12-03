vim9script
# テストの実行器（test/run.sh から使う）。
#
# 一つのテストファイルを読み込み、`Test_` で始まるグローバル関数を順に呼び、
# v:errors と例外を集めて、結果を環境変数 ONSA_TEST_LOG のファイルに書く。
# 失敗があれば終了コード 1 で Vim を終える。

const repo = expand('<sfile>:p:h:h')
execute 'set runtimepath^=' .. fnameescape(repo)
execute 'set runtimepath+=' .. fnameescape(repo .. '/after')
filetype plugin indent on
syntax on
runtime plugin/onsa.vim
set nomore noswapfile hidden
g:onsa_test_repo = repo

# テストの中で非同期の処理を待つ。Cond が真になるか、timeout（ミリ秒）を過ぎるまで待つ。
def g:WaitFor(Cond: func(): bool, timeout: number = 10000): bool
  var waited = 0
  while !Cond()
    if waited >= timeout
      return false
    endif
    sleep 10m
    waited += 10
  endwhile
  return true
enddef

# 一時ディレクトリにファイルを書く。files は「相対の経路 → 行のリスト」。
def g:MakeTree(root: string, files: dict<list<string>>)
  for [rel, lines] in items(files)
    const path = root .. '/' .. rel
    mkdir(fnamemodify(path, ':h'), 'p')
    writefile(lines, path)
  endfor
enddef

def g:RunTestFile(file: string)
  const log = empty($ONSA_TEST_LOG) ? '/dev/stdout' : $ONSA_TEST_LOG
  var out: list<string> = []
  var failed = 0
  var passed = 0
  try
    execute 'source ' .. fnameescape(file)
  catch
    out->add($'NG {file}: 読み込みで例外: {v:exception} ({v:throwpoint})')
    writefile(out, log, 'a')
    cquit!
  endtry
  var names = getcompletion('Test_', 'function')
    ->map((_, n) => substitute(n, '($', '', ''))
    ->sort()
  # ONSA_TEST_FILTER があれば、名前にそれを含むテストだけ
  if !empty($ONSA_TEST_FILTER)
    names = names->filter((_, n) => stridx(n, $ONSA_TEST_FILTER) >= 0)
  endif
  for name in names
    v:errors = []
    # 途中で止まったときに、どのテストかが分かるように
    writefile([$'..  {fnamemodify(file, ":t")} {name} を実行中'], log, 'a')
    try
      call(name, [])
    catch
      v:errors->add($'例外: {v:exception} ({v:throwpoint})')
    endtry
    # テストが開いたウィンドウとバッファを片付ける
    silent! only!
    silent! :%bwipeout!
    if empty(v:errors)
      passed += 1
      out->add($'ok  {fnamemodify(file, ":t")} {name}')
    else
      failed += 1
      out->add($'NG  {fnamemodify(file, ":t")} {name}')
      for e in v:errors
        out->add('      ' .. e)
      endfor
    endif
  endfor
  out->add($'{fnamemodify(file, ":t")}: {passed} passed, {failed} failed')
  writefile(out, log, 'a')
  if failed > 0
    cquit!
  endif
  qall!
enddef
