vim9script
# Onsa のバッファローカルの設定（SPEC.md §5.2、§6.4）。

if exists('b:did_ftplugin')
  finish
endif
b:did_ftplugin = 1

# コメントは行コメントだけ。doc コメント（`///`・`//!`）を先に並べる。
setlocal commentstring=//\ %s
setlocal comments=:///,://!,://
setlocal formatoptions+=croql

# fmt の正規形は 2 空白の字下げで、タブを使わない。
setlocal expandtab shiftwidth=2 softtabstop=2

# `gf` で `use dsp.filters.{…}` のモジュールのファイルを開く。
setlocal suffixesadd=.onsa
setlocal includeexpr=onsa#util#IncludeExpr()

b:undo_ftplugin = 'setlocal commentstring< comments< formatoptions<'
  .. ' expandtab< shiftwidth< softtabstop< suffixesadd< includeexpr<'

# ブロックの折り畳み（g:onsa_fold、syntax/onsa.vim が折り畳みの範囲を定める）。
if get(g:, 'onsa_fold', 0)
  setlocal foldmethod=syntax
  b:undo_ftplugin ..= ' | setlocal foldmethod<'
endif
